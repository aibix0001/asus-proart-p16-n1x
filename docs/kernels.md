# Kernels

| | `7.0.14-1025-p16usb4` | `7.3.4-p16s` |
|---|---|---|
| Base | Ubuntu `linux-nvidia` 7.0.0-1025.26 (stable 7.0.14) | Linux 7.3.4 |
| N1X support | Ubuntu's own, plus USB4 from the Omarchy/johannhartmann series | Omarchy aarch64 series + omarchy-pkgs PR #1958, 129 patches |
| Config | Ubuntu generic (about 8,500 modules) | Ubuntu's built-ins, modules trimmed to this machine (about 335) |
| ProArt battery, audio, keyboard | DKMS modules from proart-p16-linux | in-tree |
| Asleep (s2idle, battery) | 6–7 W | 1.4–1.5 W |
| Sleeps over ~10 h | wake normally (20 h tested) | reset the machine without the [wake timer](suspend.md#long-sleeps-reset-the-machine) |
| Build | `ubuntu/kernel/build.sh`, ~20 min | `ubuntu/kernel-matrix/`, ~5 min once ported |

I run `7.3.4-p16s` and keep the 7.0 kernel as the fallback in GRUB's *Advanced options*. Both carry the [Wi-Fi fix](wifi-mt7925.md) and the [Thunderbolt unplug fix](thunderbolt.md).

If you want a mainline kernel with less effort, look at [bsneed/n1x-kernel-ubuntu](https://github.com/bsneed/n1x-kernel-ubuntu). It builds a kernel.org 7.3 with the Omarchy recipe for Ubuntu in a container.

## Why Ubuntu's kernel needs patching

Ubuntu's `linux-nvidia` 7.0.0-1025.26 was the newest on 14 Nov 2026; `resolute-proposed` and NVIDIA's NV-Kernels `26.04_linux-nvidia` were checked too. It has two gaps:

- No driver for the N1X USB4 host routers (ACPI `NVDA8100`, `\_SB_.UBF0`–`UBF3`), i.e. no `CONFIG_USB4_PLATFORM_NHI`.
- A `power_wrap` that always releases the USB4 resources to the firmware once xHCI binds. After that the host routers cannot be used.

## `ubuntu/kernel/build.sh`

1. `apt-get source --only-source linux-nvidia=7.0.0-1025.26`.
2. Applies `ubuntu/kernel/series` in order:
   - 1070–1072 from johannhartmann's repo (pinned `280f80c`): UCSI `_DSM` and an optional power_wrap release.
   - A **transplant** of `drivers/thunderbolt`, `drivers/net/thunderbolt` and `include/linux/thunderbolt.h` from Linux 7.2.8 (sha256-checked). The USB4 series is written against 7.2.8. Ubuntu changed four files there: three security fixes, which 7.2.8 already has, and NVIDIA SAUCE in `tb.c`, which the transplant drops. That SAUCE deferred DP tunnels until a display driver binds, so watch for a dock monitor that stays dark after boot.
   - 0601/0602/0605/0606: Thunderbolt updates and a PCIe rescan after a tunnel comes up, as Omarchy applies them.
   - 1073–1089: NHI core export, `thunderbolt_platform`, N1X quirks, DP-IN retry, UCSI retries, IOMMU DMA protection.
   - 1105 (keep the tunnel Root Ports awake while a PCIe tunnel exists) and 1112 (power_wrap keeps USB4 powered by default on N1X laptops).
   - 1120 and 1121 from omarchy-pkgs PR #1958. They defer pciehp events until the devices below have resumed, and retry the SD reader's identity on resume. Without them every resume removed the SD reader.
   - Local patches in `ubuntu/kernel/patches/`: 1076 and 1083 adapted to 7.0, 9001 (build fixes for the 7.0 tree), 9002 ([Wi-Fi](wifi-mt7925.md)), 9003 ([Thunderbolt unplug](thunderbolt.md)).
3. Config: `/boot/config-7.0.0-1025-nvidia` + `CONFIG_USB4_PLATFORM_NHI=m`, trusted-key files cleared. Without a Rust toolchain three Rust drivers drop out; none exists on the P16.
4. `make bindeb-pkg LOCALVERSION=-1025-p16usb4`, same GCC as Ubuntu (15.2.0).

`PREPARE_ONLY=1` stops after patching. `install.sh` adds `pci=hpbussize=0x20,hpmmiosize=32M,hpmmioprefsize=2G` (see [Thunderbolt](thunderbolt.md)), boots the kernel once, and makes it the default only with `DEFAULT=1`.

For a newer Ubuntu kernel, bump `UBU_VER`/`UBU_ABI` in `build.sh` and `KREL` in `install.sh`, then run `PREPARE_ONLY=1` first. Once Ubuntu ships `CONFIG_USB4_PLATFORM_NHI`, this kernel is no longer needed.

## Mainline: `ubuntu/kernel-matrix/`

Plain mainline has no N1X support, so the out-of-tree platform series has to be carried over: the Omarchy aarch64 set plus the omarchy-pkgs PR #1958 branch, 591 patches against 7.3. The tools do it with git, one commit per patch:

1. `port-init.sh <dir> <patch dir> <series> <versions…>`: Linux 7.3 plus the series (all apply with fuzz 0), and each target release as a base.
2. `port-rebase.sh <dir> <version>`: cherry-picks the series onto the target. A conflict in an N1X/P16 patch (1xxx, 9xxx) stops for a manual fix (`resolve.py`, `port-continue.sh`). A conflict in a generic patch is skipped and reported.
3. `port-fork.sh` + `port-filter.sh`: a variant with only the patches this machine needs. For 7.3.4 that is the 129 patches in `series-7.3.4s.txt`; the rest are scheduler, x86 and desktop patches.
4. `wifi-fix-edit.py` and `pci-disconnected-edit.py` apply the two local fixes as exact text edits. `sbsa-gwdt-from-ubuntu.patch` takes Ubuntu's watchdog driver, which parks the watchdog across sleep on MediaTek.
5. `build-mainline.sh <dir> <version>`: Ubuntu's config as the base (so initramfs-tools, snaps, AppArmor and DKMS see what they expect). It adds every symbol the Omarchy config enables that Ubuntu's config lacks, then runs `localmodconfig` over the loaded modules plus `modules-by-alias.txt` and `extra-modules.txt`. The result is `.deb` packages that install next to Ubuntu's kernels. `GENERIC=1` skips the trimming.

Two config lessons:

- `CONFIG_USB_XHCI_MTK_V2` is not a module of its own; it is linked into `xhci-plat-hcd`, so `localmodconfig` silently drops it. Without it the five USB controllers are never handed to the SoC's power controller for sleep, and the machine draws 2.0–2.3 W asleep instead of 1.4–1.5 W. `build-mainline.sh` names it explicitly.
- `CONFIG_DPM_WATCHDOG` turns a device that hangs in suspend or resume into a panic and reboot instead of a dead machine.

A device whose driver isn't in the trimmed config won't work until you add it to `extra-modules.txt` and rebuild (about 5 minutes).

### Testing a kernel

```bash
ubuntu/kernel-matrix/boot-kernel.sh 7.3.4-p16 --reboot      # one boot only, then the default again
ubuntu/kernel-matrix/test-kernel.sh <results dir>           # Wi-Fi + GPU load tests on the running kernel
```

On AC, 7.0, 7.3.4 and 7.4-rc2 all passed the Wi-Fi test and held about 57 W and 2000 MHz on the GPU in the performance profile. 7.4-rc2 had no internal sound card (oops in the headphone codec probe), and its reboot did not complete once. NVIDIA 620 needs `nvidia-0011-build-on-linux-7.4.patch` to build on 7.4; `ubuntu/nvidia/build-dkms-deb.sh` applies it.
