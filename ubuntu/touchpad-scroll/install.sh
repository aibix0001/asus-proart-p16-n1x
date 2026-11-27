#!/bin/bash
# Touchpad scroll speed on Ubuntu 26.04 / GNOME 50.
# GNOME's touchpad speed setting only drives the pointer; mutter and libinput have no
# scroll-speed setting, and Ubuntu builds libinput without Lua plugins. This installs a small
# LD_PRELOAD shim for gnome-shell that scales two-finger scroll deltas by the number in
# ~/.config/touchpad-scroll-factor (re-read live; 1.0 = stock). Mouse wheels are not affected.
# The shim is loaded at the next login. Run as the desktop user; uses sudo for the library.
# Remove: delete ~/.config/systemd/user/org.gnome.Shell@.service.d/touchpad-scroll.conf,
#         systemctl --user daemon-reload, log out and in.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SEED=${SEED:-0.3}       # tuned on the P16 (the ThinkPad T16 needs 0.03); only used if no factor file exists

sudo gcc -O2 -Wall -shared -fPIC -o /usr/local/lib/touchpad-scroll-factor.so \
	"$HERE/touchpad-scroll-factor.c" -ldl
D=$HOME/.config/systemd/user/org.gnome.Shell@.service.d
mkdir -p "$D"
install -m 644 "$HERE/touchpad-scroll.conf" "$D/"
systemctl --user daemon-reload
[ -e "$HOME/.config/touchpad-scroll-factor" ] || echo "$SEED" > "$HOME/.config/touchpad-scroll-factor"
echo "factor: $(cat "$HOME/.config/touchpad-scroll-factor")"
if grep -q touchpad-scroll-factor "/proc/$(pgrep -x gnome-shell | head -1)/maps" 2>/dev/null; then
	echo "shim is loaded in the running gnome-shell"
else
	echo "shim installed; log out and in to load it"
fi
