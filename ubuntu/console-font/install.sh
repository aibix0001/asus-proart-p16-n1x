#!/bin/bash
# Linux text console font in the size of the GRUB menu font.
# The largest packaged console font is Terminus 16x32, 32 px on the 3840x2400 panel; GRUB uses
# 48 px. This builds TerminusBold 24x48 by doubling the 12x24 font and makes console-setup use it,
# also in the initramfs. The first second of kernel messages still uses the kernel's built-in
# 16x32 font, the largest it has.
# Remove: delete the FONT= line from /etc/default/console-setup, rm the font file,
#         setupcon --force; update-initramfs -u
# Run with: sudo ubuntu/console-font/install.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=/usr/share/consolefonts/Uni2-TerminusBold24x12.psf.gz
DST=/etc/console-setup/p16-TerminusBold48x24.psf.gz
[ -f "$SRC" ] || { echo "$SRC missing: apt install console-setup-linux"; exit 1; }
python3 "$HERE/psf-double.py" "$SRC" "$DST"
sed -i '/^FONT=/d' /etc/default/console-setup
echo "FONT=\"$DST\"   # 24x48, same height as the GRUB font" >> /etc/default/console-setup
setupcon --force --save 2>/dev/null || setupcon --force
for k in /boot/initrd.img-*; do update-initramfs -u -k "${k#/boot/initrd.img-}" >/dev/null 2>&1 || true; done
echo "tty1 is now $(stty -F /dev/tty1 size 2>/dev/null) (rows columns)"
