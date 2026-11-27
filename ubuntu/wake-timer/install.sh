#!/bin/bash
# Timer wake from suspend-to-idle for the P16.
#   ./install.sh [period-seconds]   default 0 = module loaded, no periodic wake
#   ./install.sh --remove
# Builds the module with DKMS for all installed kernels and installs the sleep hook.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
V=1.0
if [ "${1:-}" = --remove ]; then
	sudo rmmod n1x_wake_timer 2>/dev/null || true
	sudo dkms remove n1x-wake-timer/$V --all 2>/dev/null || true
	sudo rm -rf /usr/src/n1x-wake-timer-$V /etc/modules-load.d/n1x-wake-timer.conf \
		/etc/modprobe.d/n1x-wake-timer.conf /usr/lib/systemd/system-sleep/p16-wake-timer
	exit 0
fi
PERIOD=${1:-0}
sudo install -d /usr/src/n1x-wake-timer-$V
sudo install -m644 "$HERE"/n1x_wake_timer.c "$HERE"/Makefile "$HERE"/dkms.conf /usr/src/n1x-wake-timer-$V/
sudo dkms remove n1x-wake-timer/$V --all >/dev/null 2>&1 || true
sudo dkms add n1x-wake-timer/$V >/dev/null
for k in /lib/modules/*/build; do
	k=$(basename "$(dirname "$k")")
	sudo dkms install n1x-wake-timer/$V -k "$k" >/dev/null 2>&1 && echo "built for $k" || echo "NOT built for $k"
done
echo n1x_wake_timer | sudo tee /etc/modules-load.d/n1x-wake-timer.conf >/dev/null
echo "options n1x_wake_timer period=$PERIOD" | sudo tee /etc/modprobe.d/n1x-wake-timer.conf >/dev/null
sudo install -m755 "$HERE"/p16-wake-timer.sleep /usr/lib/systemd/system-sleep/p16-wake-timer
sudo rmmod n1x_wake_timer 2>/dev/null || true
sudo modprobe n1x_wake_timer
echo "loaded: period=$(cat /sys/module/n1x_wake_timer/parameters/period) s; log: /var/log/p16-wake-timer.log"
