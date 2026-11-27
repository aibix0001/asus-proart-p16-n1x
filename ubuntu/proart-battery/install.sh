#!/bin/bash
# Stop the fans in s2idle on Ubuntu: patch proart-p16-linux's proart_battery
# (DKMS source /usr/src/proart-battery-1.8) so it sends the EC Modern Standby notifications in
# suspend_late with a 3 s wait, and enable them (standby_notify=1).
#
# Without the notifications the EC keeps the fans running while the laptop sleeps. Sent as upstream
# does (suspend_noirq), the EC's delayed event on IRQ 72 ends every sleep after ~3 s (a wake loop).
# The exits are retried after resume: in resume_early the EC may not answer yet, and an EC left in
# standby keeps the fans off even under load.
#
# Re-running proart-p16-linux's install/04-battery.sh replaces the patched source: run this again
# after it. proart's apt hook rebuilds from the (patched) source, so kernel updates keep the fix.
# Remove: rm /etc/modprobe.d/p16-proart-standby.conf; sudo bash install/04-battery.sh (proart-p16-linux)
# Run with: sudo ubuntu/proart-battery/install.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
VER=1.8
SRC=/usr/src/proart-battery-$VER
PATCH=$HERE/0001-standby-notify-in-suspend-late.patch

[ -f "$SRC/proart_battery.c" ] || { echo "$SRC missing: run proart-p16-linux install/04-battery.sh first"; exit 1; }

echo "== 1/3 Patch $SRC"
if grep -q ec_standby_exit_retry "$SRC/proart_battery.c"; then
	echo "already patched"
elif grep -q proart_suspend_late "$SRC/proart_battery.c"; then
	echo "older patch in $SRC: re-run proart-p16-linux install/04-battery.sh, then this"; exit 1
else
	patch -d "$SRC" -p3 --forward --no-backup-if-mismatch < "$PATCH"
fi

echo "== 2/3 Rebuild proart-battery/$VER for every kernel with headers"
for k in /lib/modules/*/build; do
	krel=$(basename "$(dirname "$k")")
	dkms build "proart-battery/$VER" -k "$krel" --force >/dev/null
	dkms install "proart-battery/$VER" -k "$krel" --force >/dev/null
	echo "  $krel"
done

echo "== 3/3 Enable the notifications and reload the driver"
echo "options proart_battery standby_notify=1" > /etc/modprobe.d/p16-proart-standby.conf
modprobe -r proart_battery
modprobe proart_battery
sleep 1
echo "standby_notify=$(cat /sys/module/proart_battery/parameters/standby_notify)"
if grep -q ec_standby_exit_retry "$SRC/proart_battery.c"; then echo "source: patched"; else echo "source NOT patched"; exit 1; fi
