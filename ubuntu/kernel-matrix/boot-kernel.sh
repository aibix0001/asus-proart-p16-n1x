#!/bin/bash
# Boot a kernel once. GRUB's saved default is not changed, so the
# boot after that is the known-good kernel again. Usage: boot-kernel.sh <kernel release> [--reboot]
set -euo pipefail
K=$1
[ -f "/boot/vmlinuz-$K" ] || { echo "/boot/vmlinuz-$K missing"; exit 1; }
UUID=$(findmnt -no UUID /)
ID="gnulinux-advanced-$UUID>gnulinux-$K-advanced-$UUID"
sudo grep -q "gnulinux-$K-advanced-$UUID" /boot/grub/grub.cfg || { echo "no GRUB entry for $K"; exit 1; }
sudo grub-reboot "$ID"
sudo grub-editenv list
[ "${2:-}" = --reboot ] && sudo systemctl reboot
