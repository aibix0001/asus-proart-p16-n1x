#!/bin/bash
# Build a ported mainline tree as Ubuntu .deb packages.
# Usage: build-mainline.sh <matrix dir> <version> [pkg rev]
# Config: Ubuntu's linux-nvidia config as the base (so initramfs-tools, snaps, AppArmor and
# the DKMS modules see what they expect), olddefconfig on the new tree, then every option the
# Omarchy aarch64 config enables that Ubuntu's config does not know at all (the symbols the
# N1x/P16 patches add), plus the ones named below. USB_XHCI_MTK_V2 is named because it is
# not a module of its own (it is linked into xhci-plat-hcd), so localmodconfig drops it; without
# it the USB controllers are never handed to the power controller for sleep. DPM_WATCHDOG
# turns a device that hangs in suspend or resume into a panic instead of a dead machine. Unless GENERIC=1 is set, the modules are
# then trimmed to what this machine loads (localmodconfig + extra-modules.txt).
set -euo pipefail
M=$1; V=$2; REV=${3:-1}
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$M/wt-$V; B=$M/build-$V; OUT=$M/out-$V
UBU=/boot/config-7.0.0-1025-nvidia
OMA=$M/src/omarchy-pkgs-pr1958/pkgbuilds/linux-omarchy-aarch64/config.aarch64
LV=${LV:--p16}                      # kernel release suffix; set LV=-p16s for a variant
mkdir -p "$B" "$OUT"
cp "$UBU" "$B/.config"
"$SRC/scripts/config" --file "$B/.config" --set-str SYSTEM_TRUSTED_KEYS "" \
	--set-str SYSTEM_REVOCATION_KEYS "" --set-str LOCALVERSION "" -d LOCALVERSION_AUTO
make -s -C "$SRC" O="$B" olddefconfig
# symbols Ubuntu's config has no line for, set as Omarchy sets them
grep -E '^CONFIG_[A-Za-z0-9_]+=(y|m)$' "$OMA" | while IFS== read -r sym val; do
	grep -q -E "^(# )?$sym[= ]" "$UBU" && continue
	echo "$sym=$val"
done > "$B/omarchy-new.fragment"
cat >> "$B/omarchy-new.fragment" <<'F'
CONFIG_USB4_PLATFORM_NHI=m
CONFIG_ASUS_WMI=m
CONFIG_ASUS_NB_WMI=m
CONFIG_ACPI_WMI=m
CONFIG_SPI_HID_ACPI=m
CONFIG_HID_BPF=y
CONFIG_SND_SOC_SOF_OF=m
CONFIG_SND_SOC_SOF_MTK_TOPLEVEL=y
CONFIG_SND_SOC_SOF_MT8901=m
CONFIG_USB_XHCI_MTK_V2=m
CONFIG_DPM_WATCHDOG=y
CONFIG_DPM_WATCHDOG_TIMEOUT=120
F
( cd "$B" && "$SRC/scripts/kconfig/merge_config.sh" -m -O "$B" "$B/.config" "$B/omarchy-new.fragment" >/dev/null )
make -s -C "$SRC" O="$B" olddefconfig
if [ -z "${GENERIC:-}" ]; then
	# Trim to this machine: keep only the modules that are loaded now plus extra-modules.txt.
	# Built-in options stay as Ubuntu has them. Then force the fragment again, because
	# localmodconfig drops modules it has never seen loaded (the new in-tree P16 drivers).
	# modules-by-alias.txt: this machine's device IDs (/sys/devices/**/modalias) resolved with
	# modprobe against a generic build of the 7.3.4 tree, so drivers that only exist in the
	# 7.3+/7.4 trees (asus_wmi, spi_hid_acpi, snd_sof_mt8901) are kept too.
	{ lsmod; grep -h -v -E '^(#|$)' "$HERE/extra-modules.txt" "$HERE/modules-by-alias.txt" | sed 's/$/ 0 0/'; } > "$B/lsmod.p16"
	yes "" | make -s -C "$SRC" O="$B" LSMOD="$B/lsmod.p16" localmodconfig > "$M/logs/localmodconfig-$V.log" 2>&1 || true
	( cd "$B" && "$SRC/scripts/kconfig/merge_config.sh" -m -O "$B" "$B/.config" "$B/omarchy-new.fragment" >/dev/null )
	make -s -C "$SRC" O="$B" olddefconfig
	echo "modules in config: $(grep -c '=m$' "$B/.config")"
fi
"$SRC/scripts/diffconfig" "$UBU" "$B/.config" > "$M/logs/config-$V.diff" || true
for s in USB4_PLATFORM_NHI ASUS_WMI ASUS_NB_WMI HID_BPF MT7925E PINCTRL_MT8901; do
	grep -E "^CONFIG_$s=" "$B/.config" || echo "MISSING CONFIG_$s"
done
[ -z "${CONFIG_ONLY:-}" ] || exit 0
mkdir -p "$M/gnubin"; [ -x /usr/bin/gnuinstall ] && ln -sf /usr/bin/gnuinstall "$M/gnubin/install"
# no -dbg package: it is several GB and nothing here uses it
PATH="$M/gnubin:$PATH" DEB_BUILD_PROFILES=pkg.linux-upstream.nokerneldbg make -j"$(nproc)" -C "$SRC" O="$B" LOCALVERSION="$LV" \
	KDEB_PKGVERSION="$V-p16.$REV" bindeb-pkg
mv "$M"/linux-*.deb "$OUT"/ 2>/dev/null || true
rm -f "$M"/linux-upstream_*
# every driver this machine's device IDs ask for must be in the build, as a module or built in
{ sed 's#.*/##; s/\.o$//; s/\.ko$//' "$B/modules.order" "$B/modules.builtin"; } | tr - _ | sort -u > "$B/built.txt"
grep -v -E '^(#|$)' "$HERE/modules-by-alias.txt" | while read -r m; do
	grep -qx "$m" "$B/built.txt" || echo "NOT BUILT: $m"
done | tee "$M/logs/notbuilt-$V.txt"
ls -l "$OUT"
