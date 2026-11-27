#!/bin/bash
# Suspend diagnostics on Ubuntu: the same files as the Omarchy platform role.
#
#  - /etc/tmpfiles.d/p16-sleep-diag.conf sets /sys/power/pm_debug_messages=1 at boot, so the kernel
#    logs "PM: Triggering wakeup from IRQ N" on every s2idle resume
#  - /usr/lib/systemd/system-sleep/p16-sleep-diag logs lid/AC/battery and the suspend counters before
#    each suspend, and the wake IRQ with its name after it
#
# Read: journalctl -b -o short-precise --grep 'p16-sleep-diag|wakeup from IRQ'
# Remove: rm /etc/tmpfiles.d/p16-sleep-diag.conf /usr/lib/systemd/system-sleep/p16-sleep-diag
# Run with: sudo ubuntu/sleep-diag/install.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }

FILES=$(cd "$(dirname "$0")/../.." && pwd)/ubuntu/files
install -m 644 "$FILES/p16-sleep-diag.conf" /etc/tmpfiles.d/p16-sleep-diag.conf
install -m 755 "$FILES/p16-sleep-diag.sleep" /usr/lib/systemd/system-sleep/p16-sleep-diag
systemd-tmpfiles --create /etc/tmpfiles.d/p16-sleep-diag.conf
echo "pm_debug_messages=$(cat /sys/power/pm_debug_messages)"
/usr/lib/systemd/system-sleep/p16-sleep-diag pre test
journalctl -t p16-sleep-diag -n 1 --no-pager -o cat
