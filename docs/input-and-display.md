# Input and display

## Touchpad click: HID-BPF filter

The PixArt touchpad (`093A:4F01`, I2C-HID) is a haptic pressure pad with no mechanical button. The firmware reports a click when the force crosses its threshold, and an actuator plays a pulse. Even at its firmest setting the firmware clicks at about 150 g. A fast, light slide can spike past that, which turns the slide into a drag and selects text.

`touchpad/` holds a HID-BPF filter (`hid_bpf_ops` struct_ops) that:

- starts a click only when the firmware button is set **and** the force is at least **260 g** **and** the finger is not moving fast (at most 15 units, about 0.5 mm, per report);
- ends the click when the firmware releases the button, so click-and-drag keeps working when the force drops;
- mutes the firmware's own pulse and plays its own on press and release (waveform slot 5, intensity 4), so the feel matches the actual click.

```bash
sudo ubuntu/touchpad/install.sh               # build, udev rule, oneshot service, resume hook
sudo p16-touchpad-click load auto 300         # try another threshold until the next load
sudo p16-touchpad-click unload                # firmware click and pulse are back
```

To change a default permanently, edit `p16_touchpad_click.bpf.c` and re-run the installer. The installer disables proart-p16-linux's `proart-haptic.service`, which would double the pulse and keep resetting the haptic intensity. proart's `tools/check.sh` then reports `FAIL haptic click service`; that is expected. Re-running proart's `install/06-touchpad.sh` turns `proart-haptic` back on, so run this installer again after it.

Firmware quirks found on the way:

- GET_FEATURE fails for the click threshold, the haptic intensity and report `0x0B` ("device returned incorrect report (255 vs N expected)"). The settings can't be read back, and the kernel's own haptic driver doesn't activate on this pad.
- SET_FEATURE works. The waveform list (report `0x35`) is read-only: writes are acknowledged and ignored.
- With the firmware pulse at intensity 0, manual pulses (output report `0x45`) still play. Output reports are sleepable, so the filter queues them through a `bpf_wq`.

## Touchpad scroll speed

GNOME 50 has no scroll-speed setting. The touchpad speed slider only drives the pointer, and two-finger scrolling is far too fast on this pad. `ubuntu/touchpad-scroll/` is a small `LD_PRELOAD` shim for gnome-shell. It interposes `libinput_event_pointer_get_scroll_value()` and scales finger-scroll events only. Mouse wheels pass through unchanged.

```bash
ubuntu/touchpad-scroll/install.sh            # as the desktop user; then log out and in once
echo 0.3 > ~/.config/touchpad-scroll-factor  # lower = slower, 1.0 = stock; applies within a second
grep -c touchpad-scroll-factor /proc/$(pgrep -x gnome-shell)/maps   # > 0: the shim is loaded
```

If gnome-shell ever fails to start, log in on a text console and delete `~/.config/systemd/user/org.gnome.Shell@.service.d/touchpad-scroll.conf`.

## Keyboard: brightness keys and Copilot key

`sudo ubuntu/hid-asus-proart/install.sh` patches proart-p16-linux's `hid-asus` (DKMS) and builds it for every installed kernel:

- **Screen brightness keys.** The keyboard (`0B05:4B42`) sends them as Consumer usages `0x6f`/`0x70`. The driver's `QUIRK_NO_CONSUMER_USAGES` dropped everything on that page except mute and volume, so the keys did nothing on any kernel. They now arrive as `KEY_BRIGHTNESSUP`/`DOWN`, and GNOME drives the `nvidia_0` backlight.
- **Copilot key.** It sends Left Shift + Left Super + F23, the Windows chord. The driver rewrites it to Right Ctrl, the key that usually sits in that spot. To turn that off, set `options hid_asus copilot_rctrl=0` or `/sys/module/hid_asus/parameters/copilot_rctrl`.

Run it again after proart's `install/05-keyboard.sh`. To see what a key sends: `sudo libinput debug-events --show-keycodes`.

## OLED colors

The panel is a Samsung `ATNA60HC05` OLED (10 bpc, BT.2020 and HDR static metadata advertised). Its EDID primaries are wider than DCI-P3:

| | Red | Green | Blue |
|---|---|---|---|
| Panel (EDID) | 0.680, 0.319 | 0.240, 0.713 | 0.140, 0.045 |
| DCI-P3 | 0.680, 0.320 | 0.265, 0.690 | 0.150, 0.060 |
| sRGB | 0.640, 0.330 | 0.300, 0.600 | 0.150, 0.060 |

GNOME 50 offers three color modes for it: `default`, `sdr-native` and `bt2100` (HDR). `default` treats the panel as sRGB and passes content through unconverted, so the desktop and the web look oversaturated: greens too strong, skin tones too red. `sdr-native` takes the EDID primaries, and mutter converts SDR content into the panel's gamut. That looks right.

```bash
gdctl set --persistent --logical-monitor --primary --scale 2.5 \
	--monitor eDP-1 --mode 3840x2400@120.000 --color-mode sdr-native
```

The conversion uses the factory EDID values, not a measured calibration. Each monitor layout in `monitors.xml` keeps its own color mode, so set it again when a dock monitor is attached.

## Two monitors behind a dock

Tested with a Dell WD22TB4 and two 2560×1440 monitors behind a KVM switch. Both monitors share one DisplayPort link to the dock (MST). With the stock driver one monitor often stayed black while its LED showed a signal, or came up at 1080p. Two separate faults caused it:

- **Compression on every stream.** NVIDIA's DisplayPort library compresses (DSC) every MST stream as soon as the dock can decompress, even when the mode fits uncompressed. Patch 0013 tries uncompressed first and compresses only when the mode needs it.
- **A too narrow link from the dock to a monitor.** The link from the laptop to the dock trained at full width in every measurement. The dock trains its own link to each monitor, and after a mode change, a replug or a wake it sometimes uses 1 or 2 lanes instead of 4. Two lanes at HBR carry 1080p60 but not 1440p60, so the monitor stays black or falls back to 1080p. Patch 0014 reads the link the dock trained to each monitor, 3 s after every mode set and then every 10 s. If it is too narrow, it sets the streams up again, up to 8 times.

0014 logs to the kernel log without the NVIDIA debug option:

```bash
journalctl -k --grep "MST sink link"
# DP-CONN> MST sink link 0.1: 1 lane(s) at LINK_BW 0x0a, 2160 Mb/s for a stream of 7104 Mb/s, setting the streams up again (retry 1)
# DP-CONN> MST sink link 0.1: 1 lane(s) at LINK_BW 0x0a, 2160 Mb/s for a stream of 7104 Mb/s, setting the streams up again (retry 2)
# DP-CONN> MST sink links good again after 2 retries
```

`giving up` in that log means the dock kept the narrow link after 8 tries. The next mode change or a replug of the dock starts a new round.

Store the dock layout at 2560×1440@75 rather than @60. Now and then a monitor behind the dock reports a reduced fallback EDID (1080p preferred, cause not pinned down). 2560×1440@75 is in both EDIDs, @60 only in the full one, so a layout at 60 Hz falls apart whenever the fallback EDID shows up. Replugging the dock brings the full EDID back.

## Fonts on a 3840×2400 panel

- **GRUB** draws its menu at native resolution with a 16 px font, about 1.4 mm tall. `sudo ubuntu/grub-font/install.sh [size]` builds a 48 px DejaVu Sans Mono font and sets `GRUB_FONT`. This only works with Secure Boot off: with it on, GRUB only loads fonts embedded in its signed image.
- **Text console:** the largest packaged console font is TerminusBold 16x32. `sudo ubuntu/console-font/install.sh` builds a 24x48 font by doubling TerminusBold 12x24 and sets it in `/etc/default/console-setup`. That gives tty1 160×50 cells.
