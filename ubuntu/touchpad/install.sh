#!/bin/bash
# Install the HID-BPF touchpad click filter on Ubuntu.
#
# The filter (touchpad/) moves the PixArt 093A:4F01 click to 260 g, ignores click starts while the
# finger moves, mutes the firmware pulse (feature 0x09 = 0) and plays its own haptic pulse on press
# and release. It replaces proart-p16-linux's proart-haptic.service, which pulses on every firmware
# click and keeps setting 0x09 back to its strength; running both would double the pulse.
# The same udev rule, oneshot service and resume hook as the Omarchy platform role are installed
# (ubuntu/files). proart's libinput quirk stays; it works above the filter.
#
# Needs: a kernel with CONFIG_HID_BPF=y and BTF (Ubuntu linux-nvidia and 7.0.14-1025-p16usb4 have both).
# Adjust: sudo p16-touchpad-click load auto <grams>; off: sudo p16-touchpad-click unload
# Remove: p16-touchpad-click unload;
#         rm /usr/local/bin/p16-touchpad-click /etc/udev/rules.d/91-p16-touchpad-click.rules \
#            /etc/systemd/system/p16-touchpad-click.service /usr/lib/systemd/system-sleep/p16-touchpad-click;
#         systemctl enable --now proart-haptic   (to go back to proart's haptics)
# Run with: sudo ubuntu/touchpad/install.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }

REPO=$(cd "$(dirname "$0")/../.." && pwd)
FILES=$REPO/ubuntu/files

[ -r /sys/kernel/btf/vmlinux ] || { echo "kernel has no BTF (/sys/kernel/btf/vmlinux)"; exit 1; }

echo "== 1/4 Build dependencies"
apt-get install -y clang bpftool libbpf-dev make

echo "== 2/4 Build the filter"
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
cp "$REPO"/touchpad/{Makefile,p16_touchpad_click.bpf.c,p16-touchpad-click.c} "$BUILD"/
make -C "$BUILD"
install -m 755 "$BUILD/p16-touchpad-click" /usr/local/bin/p16-touchpad-click

echo "== 3/4 Load it whenever the touchpad binds, and after resume"
install -m 644 "$FILES/91-p16-touchpad-click.rules" /etc/udev/rules.d/
install -m 644 "$FILES/p16-touchpad-click.service" /etc/systemd/system/
install -m 755 "$FILES/p16-touchpad-click.sleep" /usr/lib/systemd/system-sleep/p16-touchpad-click
udevadm control --reload
systemctl daemon-reload

echo "== 4/4 Replace proart-haptic and load the filter"
if systemctl list-unit-files proart-haptic.service >/dev/null 2>&1; then
	systemctl disable --now proart-haptic.service
fi
/usr/local/bin/p16-touchpad-click load
ls -l /sys/fs/bpf/p16-touchpad-click
echo "Done. Click firmly: one pulse on press, one on release."
