#!/bin/bash
# Keyboard fixes for the ASUS ProArt P16 on Ubuntu: patch proart-p16-linux's
# hid-asus (DKMS source /usr/src/hid-asus-proart-1.2) and build it for every installed kernel.
#
#  - Screen brightness keys: the 0B05:4B42 keyboard sends them as Consumer usages 0x6f/0x70. The
#    driver gives this keyboard QUIRK_NO_CONSUMER_USAGES, which drops every Consumer usage except
#    mute and volume, so the keys did nothing. They now pass and become KEY_BRIGHTNESSUP/DOWN.
#  - Copilot key: it sends the Windows chord Left Shift + Left GUI + F23. The driver now reports
#    it as Right Ctrl (the key sits where Right Ctrl usually is). Switch off with
#    "options hid_asus copilot_rctrl=0" or at runtime in /sys/module/hid_asus/parameters/.
#  - The module is built for all kernels, also 7.3.4-p16s: its in-tree hid-asus behaves the same
#    way for both keys, and one driver for all kernels keeps the keyboard identical. (An earlier version had
#    restricted the module to 7.0 kernels with BUILD_EXCLUSIVE_KERNEL; that line is removed.)
#
# Re-running proart-p16-linux's install/05-keyboard.sh replaces the patched source: run this again
# after it.
# Remove: sudo bash install/05-keyboard.sh (proart-p16-linux)
# Run with: sudo ubuntu/hid-asus-proart/install.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
VER=1.2
SRC=/usr/src/hid-asus-proart-$VER
PATCH=$HERE/0001-brightness-keys-and-copilot-as-right-ctrl.patch

[ -f "$SRC/hid-asus.c" ] || { echo "$SRC missing: run proart-p16-linux install/05-keyboard.sh first"; exit 1; }

echo "== 1/3 Patch $SRC"
sed -i '/^BUILD_EXCLUSIVE_KERNEL=/d' "$SRC/dkms.conf"
if grep -q copilot_rctrl "$SRC/hid-asus.c"; then
	echo "already patched"
else
	patch -d "$SRC" -p1 --forward < "$PATCH"
fi

echo "== 2/3 Rebuild for every installed kernel"
dkms remove "hid-asus-proart/$VER" --all >/dev/null 2>&1 || true
dkms add "hid-asus-proart/$VER" >/dev/null 2>&1 || true
for k in /lib/modules/*; do
	k=$(basename "$k")
	[ -e "/lib/modules/$k/build/Makefile" ] || { echo "  $k: no headers, skipped"; continue; }
	if dkms install "hid-asus-proart/$VER" -k "$k" >/dev/null 2>&1; then
		echo "  $k: built"
	else
		echo "  $k: BUILD FAILED (see /var/lib/dkms/hid-asus-proart/$VER/build/make.log)"
	fi
done

echo "== 3/3 Reload the driver (the keyboard is gone for about 2 s)"
modprobe -r hid_asus || true
modprobe hid_asus
# rebind the keyboard so the driver sets it up from a clean state
if [ -e /sys/bus/i2c/drivers/i2c_hid_acpi/i2c-MKB0001:00 ]; then
	echo -n i2c-MKB0001:00 > /sys/bus/i2c/drivers/i2c_hid_acpi/unbind
	sleep 1
	echo -n i2c-MKB0001:00 > /sys/bus/i2c/drivers/i2c_hid_acpi/bind
fi
sleep 2
echo "loaded: $(modinfo -F filename hid_asus)  copilot_rctrl=$(cat /sys/module/hid_asus/parameters/copilot_rctrl 2>/dev/null)"
