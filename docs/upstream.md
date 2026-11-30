# Upstream

Fixes from this repo that belong in other projects. Links are added as things are submitted.

| Fix | Where it belongs | Here | State |
|---|---|---|---|
| mt7925: send the hardware's sequence number in ADDBA requests | Linux, mt76 (linux-wireless) | `ubuntu/kernel/patches/9002-…`, `ubuntu/kernel-matrix/wifi-fix-edit.py` | patch prepared against 7.4-rc4 |
| PCI: skip capability searches on disconnected devices | Linux, PCI (linux-pci) | `ubuntu/kernel/patches/9003-…`, `ubuntu/kernel-matrix/pci-disconnected-edit.py` | patch prepared against 7.4-rc4 |
| proart-battery: Modern Standby notifications in suspend_late, exit retried after resume | LeonMarzollDev/proart-p16-linux | `ubuntu/proart-battery/` | [pull request #7](https://github.com/LeonMarzollDev/proart-p16-linux/pull/7) (on top of #6) |
| waketimer: bind on the ProArt P16 H7607BA | amurgola/yoga-9-16n1x11-linux | `ubuntu/wake-timer/` | [pull request #1](https://github.com/amurgola/yoga-9-16n1x11-linux/pull/1) |
| long-sleep reset, sleep power, USB4 cost | omarchy-pkgs PR #1958 and #2398, bsneed/n1x-kernel-ubuntu | `docs/suspend.md` | [#1958 comment](https://github.com/omacom/omarchy-pkgs/pull/1958#issuecomment-7218280952), [#2398 comment](https://github.com/omacom/omarchy-pkgs/pull/2398#issuecomment-7218283843), [n1x-kernel-ubuntu#4](https://github.com/bsneed/n1x-kernel-ubuntu/issues/4) |
| uutils `install -D` race breaks kernel packaging | Ubuntu, Launchpad bug 2151166 | `docs/install.md` | fixed in the development series, not yet in 26.04 |

Already reported elsewhere, not duplicated:

- NVIDIA GB20B suspend: NVIDIA/open-gpu-kernel-modules#1577 (the 0010 patch here). The newer 620.70.10 and 620.73.04 still mark power management unsupported on GB20B/GB20C, so 0010 is still needed with them.
- Missing `lsp-plugins-lv2`: proart-p16-linux PR #5.
- USB4 on GB10: disabled by NVIDIA on purpose (NV-Kernels#598).
