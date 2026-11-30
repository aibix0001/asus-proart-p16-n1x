# Suspend

The P16 sleeps in s2idle; "deep" never resumes. proart-p16-linux sets s2idle in `/etc/systemd/sleep.conf.d/`. The kernel's `/sys/power/mem_sleep` still shows `deep` after every boot, but `systemctl suspend` and the lid both go through systemd, which uses s2idle.

## What works

On `7.3.4-p16s`, a lid-closed sleep holds with no self-wake. The fans and the power LED stop, and resume takes about 0.25 s. Checked after every resume: GPU at P8 and CUDA working, the Thunderbolt devices and the 10 GbE link with its IP address, the touchpad filter, the color mode and the backlight. Speakers and microphone worked after every sleep. The headphone jack is not tested after sleep.

Sleep with the Dell WD22TB4 dock attached works as well: 20 minutes asleep, and after the wake the dock's USB devices, the 10 GbE enclosure behind it and both monitors were back. One monitor link came back at 1 lane; NVIDIA patch 0014 set it up again after 2 retries (see [Two monitors behind a dock](input-and-display.md#two-monitors-behind-a-dock)).

## Fans in s2idle

The EC only stops the fans when it gets the Modern Standby notifications (PEPD `_DSM` `11e00d56-…`: display off `0xb7`, Modern Standby entry `0x9a`, LPS0 entry `0xae`, then the exits `0xaf`, `0x9b`, `0xb8`). The arm64 kernel never calls that `_DSM`.

- **Mainline 7.3.4:** omarchy-pkgs PR #1958 patch 1123 sends them. Nothing to do.
- **Ubuntu 7.0:** proart-p16-linux's `proart_battery` can send the same EC commands (`standby_notify`), but ships it off. It sends them in `suspend_noirq`. The EC answers the entry about 3 s later with an event on its wake line (IRQ 72), and with device IRQs already off that event ends the sleep. With the lid closed, logind suspends again, and the result is a wake loop with the fans on.

`ubuntu/proart-battery/0001-standby-notify-in-suspend-late.patch` fixes it the way patch 1123 does:

- It sends the entry in `suspend_late` and then waits 3 s (s2idle only), so the EC's event is handled while IRQs still work.
- It sends the exit in `resume_early` and **retries it after resume** (`PM_POST_SUSPEND`, 20 × 100 ms). In `resume_early` the EC often doesn't answer yet. After a 9-minute sleep all three exit commands failed, and the EC then kept the fans off even at 75 °C under load.
- It sends an exit at module load, so `modprobe -r proart_battery && modprobe proart_battery` recovers a stuck EC.

Every suspend takes 3 s longer to enter. `sudo ubuntu/proart-battery/install.sh` patches the DKMS source, rebuilds it and sets `standby_notify=1`.

## Sleep power

`ubuntu/sleep-diag/install.sh` installs a sleep hook that logs the wake IRQ, lid, charger and battery around every suspend, plus the duration, energy and average power (`journalctl -t p16-sleep-diag`, `/var/log/p16-sleep-power.csv`). Only runs on battery mean anything, and short runs read too high. Treat a 20-minute probe as good to about 0.3 W.

| Kernel | Asleep on battery |
|---|---|
| `7.3.4-p16s`, USB controllers handed to the power controller | 1.4–1.5 W (the baseline moves between boots: 1.39 to 1.49 W) |
| `7.3.4-p16s` without `CONFIG_USB_XHCI_MTK_V2` | 2.0–2.3 W |
| `7.0.14-1025-p16usb4` | 6–7 W, emptied the battery overnight |

Probes on `7.3.4-p16s` (20 min on battery each, BIOS 305):

| Change | Asleep |
|---|---|
| none (USB4 kept) | 1.39–1.49 W |
| link power saving for Wi-Fi and SD (`ubuntu/sleep-power/link-pm.sh on wifi sd`) | 1.44 W: inside the spread |
| plug wake off on the USB4 routers | 1.39 W: inside the spread |
| both of the above together | 1.59 and 1.73 W: worse |
| `power_wrap_drv.usb4_release=1` (no USB4 until reboot) | 0.58 W |
| USB4 driver not loaded, USB4 released 10 min after boot | 0.48 W |
| BIOS 303 → 305 | no change |
| `acpi.n1x_coordinated_s2idle=0` | 5.3 W: the coordinated mode is what gives the low figure |

The last watt is the USB4 hardware, which stays powered through sleep so that docks survive it. Releasing it gives 0.5–0.6 W but no Thunderbolt until the next boot. Once released, loading the USB4 driver hangs the SoC firmware. Once the driver has claimed the host interfaces, no sequence of power controller requests gets back to that figure. I keep USB4.

**Warning:** don't send a power controller request (`/sys/bus/platform/devices/NVDA6210:00/pwrap_*`) for a device that no driver has claimed. A probe request for the unused fourth USB4 interface hung the SoC firmware. The SoC reset, the next boot froze, and the machine needed a cold power cycle. Removing a PCI device without a driver is also a bad idea: the second SSD removed from the bus raised the sleep figure to 14.3 W, because its link stayed up.

`ubuntu/sleep-power/drips-telemetry.py` reads the N1X firmware's idle-state counters and the last DRIPS record from `/dev/mem`. It is read-only and needs root, and some of the field meanings are inferred.

## Long sleeps reset the machine

On `7.3.4-p16s` (BIOS 303), a sleep of about ten hours or more ends in a reset at the first wake. The firmware restarts the machine and the session is lost. The next boot has an ACPI BERT record with a MediaTek vendor section (`3c1e3f4b-1e1a-43df-af28-59820e958e3c`, "MTKID"), which appears after every failed wake and after no other boot.

| Asleep | Power | Wake by | Result |
|---|---|---|---|
| 44 min to 4.8 h (several) | battery | lid | woke |
| 6.8 h | battery | lid | woke |
| 9.7 h | battery | lid | reset |
| 10.4 h | charger | timer | reset |
| 11.7 h | battery | lid | reset |
| 14.3 h | battery | EC low-battery event | reset |
| 19 h | battery | lid | reset |
| 20.2 h on the Ubuntu 7.0 kernel | charger | lid | woke |

So it depends on how long the machine stays asleep in one stretch, not on the power source or the wake source. The 7.0 kernel never reaches the deep sleep state and is not affected. The Lenovo Yoga 9 N1X shows the same limit (8.9 h woke, 10.3 h didn't). The SBSA watchdog is ruled out: Ubuntu's driver, which parks it across sleep, made no difference with a watchdog armed. The cause is unknown. In the sleep path the two kernels differ in the deep sleep patches (1021, 1023, 1125, 1127) and the LPS0 notifications (1111, 1123).

### Workaround: wake every two hours

The machine has no working wake alarm: `rtc-efi` can't wake it. amurgola's `n1x_wake_timer` (from yoga-9-16n1x11-linux, GPL-2.0) uses a spare always-on timer frame of the SoC as a wake source (GTDT frame 1, GSI 731). The P16 has the same timer block as the Yoga; the only change here is the DMI match.

```bash
sudo ubuntu/wake-timer/install.sh 7200     # DKMS module, period=7200, sleep hook
```

With `period=7200` the timer wakes the machine every two hours, and the sleep hook suspends it again after 6 s. Two nights (12.5 h on the charger and 10 h on battery) each had five timer wakes and a clean final wake. The wakes cost nothing measurable: 2.11 W asleep against 2.13 W over the whole night (measured before the USB controller fix).

| What | Where |
|---|---|
| period | `/etc/modprobe.d/n1x-wake-timer.conf`; at runtime `/sys/module/n1x_wake_timer/parameters/period` (0 = off) |
| one timed wake | `echo N \| sudo tee /sys/module/n1x_wake_timer/parameters/seconds`, then suspend (with period 0) |
| log | `/var/log/p16-wake-timer.log` |
| remove | `ubuntu/wake-timer/install.sh --remove` |

The timer also makes unattended sleep tests possible.

## Other notes

- An EC event right after the charger is plugged in or out ends a sleep after about 4 s. Wait a couple of minutes after switching power before suspending, if you are measuring.
- A full battery reports no discharge for the first watt-hours (more than 6 Wh seen), so short sleeps from 100 % read as 0 W.
- Hibernation is not set up.
