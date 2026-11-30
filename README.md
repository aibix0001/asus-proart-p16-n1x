# Ubuntu 26.04 on the ASUS ProArt P16 (H7607BA, NVIDIA N1X / RTX Spark)

This is how I run Ubuntu 26.04 on an ASUS ProArt P16 H7607BA, the arm64 laptop with NVIDIA's N1X SoC (20 cores, GB20B GPU). It holds the scripts, patches and measurements of about three weeks of work in November 2026. The machine is my daily driver with this setup.

It builds on community work and does not replace it:

- [LeonMarzollDev/proart-p16-linux](https://github.com/LeonMarzollDev/proart-p16-linux) gives the base install: Ubuntu's `linux-nvidia` kernel and DKMS drivers for battery, audio and keyboard.
- [johannhartmann/asus-proart-p16-rtx-spark-linux](https://github.com/johannhartmann/asus-proart-p16-rtx-spark-linux) supplies the USB4 and UCSI patches.
- The [Omarchy](https://github.com/omacom/omarchy-pkgs) aarch64 kernel series, with PR #1958's coordinated s2idle work, is the base of the mainline kernel.
- [amurgola/yoga-9-16n1x11-linux](https://github.com/amurgola/yoga-9-16n1x11-linux) provides the wake timer for the Lenovo Yoga 9 N1X.
- [bsneed/n1x-kernel-ubuntu](https://github.com/bsneed/n1x-kernel-ubuntu) is a related kernel build for Ubuntu.

What this repo adds on top: a mainline 7.3.4 kernel packaged for Ubuntu, NVIDIA 620 built from source with the N1X patches, and fixes for Wi-Fi stalls, Thunderbolt unplug freezes, fans running in sleep and long sleeps that reset the machine. It also has a firmer touchpad click and a few comfort fixes.

## Status

Tested on BIOS H7607BA.303 and .305 (305 since 23 Nov 2026, from LVFS via `fwupdmgr`).

| Area | State | Details |
|---|---|---|
| Keyboard, touchpad, touchscreen | works | brightness keys and Copilot key need the patched `hid-asus`, see [input and display](docs/input-and-display.md) |
| Touchpad click | works, firmer | HID-BPF filter: click at 260 g instead of ~150 g, no drag from fast slides |
| Battery, charger, fans, power profiles, charge limit | works | `proart_battery` from proart-p16-linux |
| Speakers, microphone, headphones | works | `proart_audio`; install `lsp-plugins-lv2` or PipeWire won't start |
| GPU, CUDA | works | NVIDIA 620.70.06 + N1X patches, CUDA 13.4, see [NVIDIA and CUDA](docs/nvidia-cuda.md) |
| Thunderbolt / USB4 docks, 10 GbE | works | needs a kernel with the N1X USB4 driver, see [kernels](docs/kernels.md) and [Thunderbolt](docs/thunderbolt.md) |
| Wi-Fi (MT7925) | works with a patch | without it: 10–30 % loss and stalls of up to a minute, see [Wi-Fi](docs/wifi-mt7925.md) |
| Suspend (s2idle) | works | about 1.4–1.5 W asleep, fans off; sleeps over ~10 h reset the machine unless a wake timer breaks them up, see [suspend](docs/suspend.md) |
| Hibernation | not attempted | |
| NPU | no driver | |

## Install order

The base install comes from proart-p16-linux, and the pieces from this repo go on top of it. Every script prints what it does. The full order, with checks, is in [install](docs/install.md).

```bash
# 1. base: proart-p16-linux (kernel, NVIDIA, audio, battery, keyboard, touchpad, ...)
# 2. kernel: either the patched Ubuntu kernel or the mainline 7.3.4 build
ubuntu/kernel/build.sh && sudo ubuntu/kernel/install.sh
# 3. NVIDIA 620 + CUDA 13.4
ubuntu/nvidia/build-dkms-deb.sh && sudo ubuntu/nvidia/install.sh
# 4. platform fixes
sudo ubuntu/proart-battery/install.sh     # fans off in s2idle
sudo ubuntu/wake-timer/install.sh 7200    # two-hour wake: avoids the long-sleep reset
sudo ubuntu/touchpad/install.sh           # firmer touchpad click
sudo ubuntu/hid-asus-proart/install.sh    # brightness keys, Copilot key as Right Ctrl
```

## Layout

| Path | What |
|---|---|
| `ubuntu/kernel/` | Ubuntu's `linux-nvidia` 7.0.14 plus the N1X USB4 driver, the Wi-Fi fix and the PCI unplug fix, as `.deb` packages |
| `ubuntu/kernel-matrix/` | tools to port the Omarchy N1X series to mainline 7.3.4 / 7.4-rc and build it as Ubuntu `.deb` packages, plus the Wi-Fi, GPU and Thunderbolt test scripts |
| `ubuntu/nvidia/` | NVIDIA 620.70.06 open modules from full source with N1X patches 0003–0010, 0013 and 0014, as a DKMS `.deb`; CUDA install |
| `ubuntu/proart-battery/` | patch for proart-p16-linux's `proart_battery`: Modern Standby notifications that actually hold sleep |
| `ubuntu/wake-timer/` | `n1x_wake_timer` (from amurgola, GPL-2.0) with a P16 DMI match and a sleep hook |
| `ubuntu/touchpad/`, `touchpad/` | HID-BPF click filter for the PixArt haptic pad |
| `ubuntu/touchpad-scroll/` | two-finger scroll speed for GNOME, which has no setting for it |
| `ubuntu/hid-asus-proart/` | patch for the keyboard driver |
| `ubuntu/sleep-diag/`, `ubuntu/sleep-power/` | sleep diagnostics and power measurement |
| `ubuntu/grub-font/`, `ubuntu/console-font/` | readable GRUB and console fonts on the 3840×2400 panel |
| `ubuntu/files/` | udev rule, units and sleep hooks used by the touchpad and sleep-diag installers |
| `cuda/` | CUDA smoke test |
| `docs/` | how each part works, what was measured, what is still open |

## Upstream

The Wi-Fi fix (mt76) and the PCI unplug fix are kernel patches written for mainline. The fan and wake-timer changes are proposed to the projects they belong to. Until those are merged, the patches here are the working copies. See [upstream](docs/upstream.md).

## Notes

- This is one person's machine, not a distribution. The scripts assume Ubuntu 26.04 arm64 on this laptop and check for it where it matters. Read a script before running it as root.
- Most of the analysis, code and measurements were done with Claude Code (Anthropic's coding agent) working on the machine. Everything listed as working was tested on the hardware. Anything that wasn't is marked as such.
- Licenses: this repo is Apache-2.0, except for the kernel patches and `ubuntu/wake-timer/n1x_wake_timer.c` (GPL-2.0, as the code they change) and the NVIDIA patches (MIT/GPL-2.0, see `ubuntu/nvidia/patches/LICENSE`).
