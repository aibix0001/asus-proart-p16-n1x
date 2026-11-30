# NVIDIA 620 and CUDA

proart-p16-linux installs Ubuntu's NVIDIA 615. This repo replaces it with 620.70.06 and N1X patches (`ubuntu/nvidia/patches/`): 0003–0010 are the set Omarchy ships, 0013 and 0014 are from this repo:

| Patch | What |
|---|---|
| 0003 | OLED eDP brightness over AUX |
| 0004 | both displays of a dock on one N1X USB4 port |
| 0005–0007 | DP link retraining after unplug, fresh mode set and retraining for sinks behind a USB4 tunnel |
| 0008 | nvkms semaphore callback leak |
| 0009 | USB-C connectors reported as DisplayPort |
| 0010 | allow suspend on GB20B/GB20C |
| 0013 | two monitors on one dock link: compress (DSC) only when the mode does not fit uncompressed |
| 0014 | set the streams up again when the dock trained a too small link to a monitor (black monitor, LED on) |

## Why build from source

NVIDIA's CUDA repo (`ubuntu2604/sbsa`) has 620.70.06, but its `nvidia-dkms-open` ships the RM and modeset cores precompiled (`nv-kernel.o_binary`). Most of the patches change exactly those cores. So `build-dkms-deb.sh` packages the full `NVIDIA-kernel-module-source-620.70.06` tarball (sha512-checked), patched, as `nvidia-dkms-open-p16`. It `Provides` `nvidia-dkms-kernel` and replaces `nvidia-dkms-open`, and DKMS builds everything from source for every kernel with headers. That takes about 40 s per kernel.

## What `install.sh` does

- Adds NVIDIA's repo (`cuda-keyring`) and pins the driver with `nvidia-driver-pinning-620.70.06`.
- Installs `nvidia-headless-no-dkms-open`, the GL/decode/encode/extra/fbc libraries and `xserver-xorg-video-nvidia`, not the `nvidia-driver-open` meta package, which insists on NVIDIA's own `nvidia-dkms-open`.
- **Purges** the 615 packages in the same transaction. A plain remove left 615's `modprobe.d` file and its `nvidia-suspend`/`-resume` service links. Those must not run next to `NVreg_UseKernelSuspendNotifiers=1`.
- Re-runs `nvidia-compute-utils`' postinst. Purging 615 deletes the `nvidia-persistenced` user that 620's daemon needs too ("Failed to find user ID" at boot).
- Installs `cuda-toolkit-13-4` and `/etc/profile.d/cuda.sh`.

`ubuntu/kernel/install.sh` uses the installed `nvidia-dkms-open-p16` for a new kernel and only falls back to Ubuntu's 615 DKMS without it.

Module options come from `nvidia-kernel-common`: `UseKernelSuspendNotifiers=1`, `PreserveVideoMemoryAllocations=1`, `EnableS0ixPowerManagement=1`.

## Check

```bash
nvidia-smi --query-gpu=driver_version --format=csv     # 620.70.06
. /etc/profile.d/cuda.sh && nvcc -arch=sm_121 -o /tmp/vector-add cuda/vector-add.cu && /tmp/vector-add
```

The GPU is `sm_121`. GPU P8 at idle and CUDA work after every resume.

## GPU power

With the ASUS WMI driver (in-tree on the mainline kernel), the GPU's power budget follows the platform profile: about 22 W in quiet and 55 W in balanced and performance. Without ASUS WMI it sits at a fixed ~32 W. On AC every kernel here held about 57 W and 2000 MHz under load in the performance profile.
