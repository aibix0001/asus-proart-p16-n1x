# Thunderbolt / USB4

Tested with a Dell WD22TB4 Thunderbolt dock (USB, two DisplayPort monitors, charging, a 10 GbE enclosure chained behind it), a Thunderbolt 3 enclosure (Titan Ridge) with an Intel 82599 dual SFP+ 10 GbE card (`ixgbe`), and an NVMe enclosure.

## Requirements

- A kernel with the N1X USB4 host-router driver (`thunderbolt_platform`); see [kernels](kernels.md). Three of the four host interfaces (`NVDA8100:00`–`02`) bind; the firmware disables the fourth.
- USB4 not released to the firmware. Both kernels here keep it by default. `power_wrap_drv.usb4_release=1` releases it, which saves about 1 W asleep but disables USB4 until the next boot (see [suspend](suspend.md#sleep-power)).
- `pci=hpbussize=0x20` on the kernel command line. The firmware gives each USB4 tunnel Root Port a single bus number, so anything behind a dock fails with "No bus number available for hot-added bridge". `ubuntu/kernel/install.sh` sets it in `/etc/default/grub.d/90-p16-usb4.cfg`.
- `hpmmiosize=32M,hpmmioprefsize=2G` in the same `pci=` option. Each tunnel Root Port otherwise reserves only 2 MB of memory for hot-plug. A dock's PCIe switch uses that up, and a device chained behind the dock gets no memory: "can't assign; no space", then the driver fails (`ixgbe ... failed with error -5`). Without a reboot, `echo 1 > /sys/bus/pci/devices/<dock upstream port>/remove` and `echo 1 > /sys/class/pci_bus/<root port bus>/rescan` pack it in until the next plug-in.

```bash
ls /sys/bus/thunderbolt/devices/      # domain0..2, plus devices when plugged in
boltctl list
sudo dmesg | grep -E 'USB4: release|thunderbolt-platform|No bus number'
```

The kernel reports the tunnelled PCIe link to the 10 GbE card as 2.5 GT/s x4. I haven't measured throughput.

## Unplug freezes the machine for 30–40 s

Pulling a Thunderbolt enclosure took 31 to 39 s to process, and pointer and keyboard froze for seconds at a time. On a surprise removal pciehp marks the devices behind the port as disconnected. But the PCI capability searches read config space through a path that skips that check. So every read of the vanished device stalls while holding `pci_lock` with interrupts off. perf put 90 of 92 pciehp samples in `pci_find_next_ext_capability()`.

`ubuntu/kernel/patches/9003-…` (7.0) and `ubuntu/kernel-matrix/pci-disconnected-edit.py` (7.3+) make `pci_find_next_capability()`, `pci_find_capability()` and `pci_find_next_ext_capability()` return early for a disconnected device. With the patch the removal completes in about 1 s and nothing freezes. The patch is written for mainline, see [upstream](upstream.md).

`ubuntu/kernel-matrix/tb-unplug-trace.sh` and `tb-state-record.py` record what the kernel does during an unplug.

## Still open

- A crash on plug-in, seen once in five plug-ins on 7.3.4. The link dropped 2 s after coming up, and pciehp hit an alignment fault in `quirk_usb_early_handoff()` while reading the enclosure's xHCI, which had vanished. Hot-plug on that port was dead until reboot. Not fixed.
- Shutdown hung twice, both times after a kernel oops earlier in the same boot. Boots without an oops shut down normally.

## Displays

Dock displays need NVIDIA patches 0004–0007 (see [NVIDIA](nvidia-cuda.md)). The Ubuntu 7.0 kernel no longer has NVIDIA's DP-tunnel deferral (see [kernels](kernels.md)). If a monitor on a dock stays dark after boot, replug it.
