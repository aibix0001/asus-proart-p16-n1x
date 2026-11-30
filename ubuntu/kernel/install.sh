#!/bin/bash
# Install the kernel built by build.sh next to Ubuntu's linux-nvidia.
#
#  1. linux-image + linux-headers from $OUT (postinst: initramfs, GRUB, proart DKMS modules)
#  2. NVIDIA via DKMS: Ubuntu's prebuilt module only matches its own kernel ABI. Uses our patched
#     620 (ubuntu/nvidia) when installed, else Ubuntu's 615
#  3. pci=hpbussize=0x20: the firmware gives each USB4 tunnel Root Port a single bus
#     number, so a dock's or NIC's PCIe switch fails with "No bus number available for
#     hot-added bridge" and nothing behind it enumerates.
#     hpmmiosize=32M,hpmmioprefsize=2G: the default 2 MB memory reserve is used up by a
#     dock's PCIe switch, so a device chained behind the dock gets no BARs ("can't assign; no space")
#  4. Boot it once (grub-reboot); after checking it, make it the default with
#     DEFAULT=1 or: grub-set-default '<id printed below>'
#
# Remove: boot another kernel; apt remove linux-image-$KREL linux-headers-$KREL;
#         rm /etc/default/grub.d/90-p16-usb4.cfg; update-grub
# Run with: sudo ubuntu/kernel/install.sh   (DEFAULT=1 to make it the default right away)
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$HERE/out}
KREL=7.0.14-1025-p16usb4
NV=615

echo "== 1/4 Kernel $KREL"
apt-get install -y "$OUT"/linux-image-"$KREL"_*.deb "$OUT"/linux-headers-"$KREL"_*.deb

echo "== 2/4 NVIDIA (DKMS)"
# With our patched 620 (ubuntu/nvidia) installed, DKMS has already built it for the new
# headers; installing Ubuntu's 615 DKMS here would conflict with it and remove it.
if dpkg -s nvidia-dkms-open-p16 >/dev/null 2>&1; then
	echo "nvidia-dkms-open-p16 installed: using it"
else
	apt-get install -y "nvidia-dkms-$NV-open"
fi
dkms status nvidia | grep -q "$KREL.*installed" || { echo "nvidia DKMS module missing for $KREL"; exit 1; }

echo "== 3/4 Kernel parameter pci=hpbussize=0x20,hpmmiosize=32M,hpmmioprefsize=2G"
cat > /etc/default/grub.d/90-p16-usb4.cfg <<'EOF'
# room for bus numbers and memory behind the N1X USB4 tunnel ports
# (Thunderbolt docks/NICs, also devices chained behind a dock)
GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT pci=hpbussize=0x20,hpmmiosize=32M,hpmmioprefsize=2G"
EOF
update-grub

echo "== 4/4 Boot entry"
sub=$(grep -oE "submenu .*\\\$menuentry_id_option 'gnulinux-advanced-[^']+'" /boot/grub/grub.cfg | head -1 |
	grep -oE "'gnulinux-advanced-[^']+'" | tr -d "'")
ent=$(grep -oE "'gnulinux-$KREL-advanced-[^']+'" /boot/grub/grub.cfg | head -1 | tr -d "'")
[ -n "$sub" ] && [ -n "$ent" ] || { echo "GRUB entry for $KREL not found"; exit 1; }
if [ -n "${DEFAULT:-}" ]; then
	grub-set-default "$sub>$ent"
else
	grub-reboot "$sub>$ent"
	echo "Next boot only. Make it the default afterwards with: sudo grub-set-default '$sub>$ent'"
fi
grub-editenv list
