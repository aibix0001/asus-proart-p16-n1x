#!/bin/bash
# Readable GRUB menu on the P16's 3840x2400 panel.
# GRUB draws its menu at the native resolution with its own 16 px font (unicode.pf2), about 1.4 mm
# tall on this 16-inch panel. The console font from /etc/default/console-setup does not apply
# to GRUB. This builds a larger GRUB font from DejaVu Sans Mono and points GRUB_FONT at it.
# Secure Boot is off on this machine; with Secure Boot on, GRUB only loads fonts that are
# embedded in its signed image, and this would have no effect.
# Usage: sudo ubuntu/grub-font/install.sh [size in px, default 48]
# Remove: rm /etc/default/grub.d/92-p16-font.cfg /boot/grub/fonts/p16-menu.pf2 && update-grub
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }
SIZE=${1:-48}
TTF=/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf
[ -f "$TTF" ] || { echo "$TTF missing: apt install fonts-dejavu-core"; exit 1; }
grub-mkfont --size="$SIZE" --output=/boot/grub/fonts/p16-menu.pf2 "$TTF"
cat > /etc/default/grub.d/92-p16-font.cfg <<CFG
# larger menu font for the 3840x2400 panel (built by ubuntu/grub-font/install.sh)
GRUB_FONT=/boot/grub/fonts/p16-menu.pf2
CFG
update-grub 2>&1 | tail -1
grep -n 'p16-menu' /boot/grub/grub.cfg | head -2
echo "GRUB font: ${SIZE} px. It shows at the next boot."
