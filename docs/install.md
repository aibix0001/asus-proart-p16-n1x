# Install

Starting point: Ubuntu 26.04 (arm64 ISO) on the P16. The installer's generic kernel has no driver for the internal keyboard and touchpad, so the live session needs a USB keyboard and mouse.

## 1. Base: proart-p16-linux

```bash
git clone https://github.com/LeonMarzollDev/proart-p16-linux && cd proart-p16-linux
sudo bash install/01-kernel.sh && sudo bash install/02-nvidia.sh && sudo reboot
sudo apt-get install -y lsp-plugins-lv2          # not installed by any step, see below
for s in 03-audio 04-battery 05-keyboard 06-touchpad 07-video-firefox 08-camera 09-snap-gpu 10-power 11-protect; do
	sudo bash install/$s.sh
done
sudo reboot
user/install-user.sh && bash tools/check.sh
```

`01-kernel.sh` sets `acpi_osi="!Windows 2022"`. Without it the firmware hides the SSPM power controller, and there is no keyboard and no touchpad. It also selects s2idle for sleep: "deep" never resumes on this machine.

Gotchas:

- **`lsp-plugins-lv2`**: the PipeWire crossover (`60-proart-2way.conf`) loads its limiter. Without the package PipeWire exits at start, hits the systemd start limit, and there is no audio at all.
- **uutils `install`**: Ubuntu 26.04's default coreutils are the Rust uutils. Their `install -D` fails when parallel jobs create the same directory, which breaks `make bindeb-pkg -jN` in `dtbs_install` ("cannot create directory …/amlogic"). The kernel build scripts here put GNU's `/usr/bin/gnuinstall` first in `PATH`. The fix is released in the development series; Launchpad bug 2151166 tracks it for 26.04.

## 2. Kernel

Pick one. Both can be installed side by side; see [kernels](kernels.md) for the trade-offs.

**Patched Ubuntu kernel** `7.0.14-1025-p16usb4`: the smaller step from the base install. You get Thunderbolt docks and the two fixes, but it draws 6–7 W asleep.

```bash
sudo sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources && sudo apt-get update
ubuntu/kernel/build.sh            # ~20 min on the P16; .debs land in ubuntu/kernel/out/
sudo ubuntu/kernel/install.sh     # boots the new kernel once; DEFAULT=1 makes it the default
```

**Mainline 7.3.4** (`7.3.4-p16s`): what I run day to day, at 1.4–1.5 W asleep. It is built from the Omarchy N1X series with the tools in `ubuntu/kernel-matrix/`. That takes more work; see [kernels](kernels.md).

## 3. NVIDIA 620 and CUDA

```bash
ubuntu/nvidia/build-dkms-deb.sh   # patched full module source → ubuntu/nvidia/out/nvidia-dkms-open-p16_*.deb
sudo ubuntu/nvidia/install.sh     # NVIDIA repo + pin, purge 615, 620 userspace + DKMS + cuda-toolkit-13-4
sudo reboot
. /etc/profile.d/cuda.sh && nvcc -arch=sm_121 -o /tmp/vector-add cuda/vector-add.cu && /tmp/vector-add   # PASS
```

Details: [NVIDIA and CUDA](nvidia-cuda.md).

## 4. Platform fixes

```bash
sudo ubuntu/proart-battery/install.sh     # 7.0 kernel only: fans off in s2idle (standby_notify=1, patched driver)
sudo ubuntu/wake-timer/install.sh 7200    # mainline kernel: wake every 2 h while asleep, avoids the long-sleep reset
sudo ubuntu/sleep-diag/install.sh         # optional: wake reason and sleep power in the journal
```

On the mainline kernel the battery and EC code is in-tree and the series sends the sleep notifications itself, so the proart-battery patch is only for the Ubuntu 7.0 kernel. Re-running proart-p16-linux's `install/04-battery.sh` restores the unpatched battery driver, so run `ubuntu/proart-battery/install.sh` again afterwards. Details: [suspend](suspend.md).

## 5. Input and display

```bash
sudo ubuntu/touchpad/install.sh           # HID-BPF click filter; disables proart-haptic.service
sudo ubuntu/hid-asus-proart/install.sh    # brightness keys, Copilot key → Right Ctrl
ubuntu/touchpad-scroll/install.sh         # scroll speed shim for GNOME; log out and in once
sudo ubuntu/grub-font/install.sh          # 48 px GRUB font (Secure Boot off only)
sudo ubuntu/console-font/install.sh       # 24x48 console font
```

As the desktop user, set the panel's color mode (the same as *Settings → Displays → Color Mode*):

```bash
gdctl set --persistent --logical-monitor --primary --scale 2.5 \
	--monitor eDP-1 --mode 3840x2400@120.000 --color-mode sdr-native
```

After the touchpad filter, proart's `tools/check.sh` reports `FAIL haptic click service`. That is intended: `proart-haptic` would double the pulse. Details: [input and display](input-and-display.md).

## Checks

```bash
ls /sys/bus/thunderbolt/devices/                   # domain0..2, plus devices when plugged in
sudo dmesg | grep -E 'USB4: release|thunderbolt-platform|No bus number'
boltctl list                                       # dock or adapter authorized
nvidia-smi --query-gpu=driver_version --format=csv # 620.70.06
dkms status                                        # every module built for every kernel
cat /sys/power/mem_sleep                           # systemd uses s2idle regardless of the default shown
```
