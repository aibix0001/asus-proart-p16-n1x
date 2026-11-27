#!/bin/bash
# Build the Ubuntu linux-nvidia kernel with N1X USB4/Thunderbolt support for the
# ASUS ProArt P16 as side-by-side .deb packages.
#
# Ubuntu's linux-nvidia has no driver for the N1X USB4 host routers (ACPI NVDA8100,
# CONFIG_USB4_PLATFORM_NHI) and its power_wrap always releases their power at boot.
# This takes the Ubuntu source, swaps in the Linux 7.2.8 Thunderbolt subsystem (the
# base of the reference series), applies ./series and builds with Ubuntu's config
# plus CONFIG_USB4_PLATFORM_NHI=m.
#
# Needs: deb-src enabled; build deps (build-essential bc bison flex libssl-dev
# libelf-dev dwarves rsync cpio kmod zstd debhelper libdw-dev gawk); Ubuntu's own
# linux-image-7.0.0-$UBU_ABI-nvidia installed, whose /boot/config-* is the base config.
# Output: $OUT/linux-{image,headers,libc-dev}-<KREL>_*.deb
# Usage: ubuntu/kernel/build.sh            (WORK=... OUT=... JOBS=... to override;
#        PREPARE_ONLY=1 stops after patching)
set -euo pipefail

UBU_VER=7.0.0-1025.26                 # Ubuntu linux-nvidia source version
UBU_ABI=1025
REF_REPO=https://github.com/johannhartmann/asus-proart-p16-rtx-spark-linux
REF_COMMIT=280f80cd91b470059a254bdf0eddb717a920c2ee
TB_BASE=7.2.8
TB_BASE_SHA256=12e8d5a973d1ad7c5a5c69882e4022b131ed715db7003fdcd760ddf8c3e51941
LOCALVERSION=-${UBU_ABI}-p16usb4
PKG_REV=5                             # bump when the patch set changes

HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$HERE/work}
OUT=${OUT:-$HERE/out}
JOBS=${JOBS:-$(nproc)}
SRC=$WORK/linux-nvidia-7.0.0
BUILD=$WORK/build
GIT="git -C $SRC -c user.name=build -c user.email=build@localhost"

BASE_CONFIG=/boot/config-7.0.0-$UBU_ABI-nvidia
[ -f "$BASE_CONFIG" ] || { echo "$BASE_CONFIG missing: install linux-image-7.0.0-$UBU_ABI-nvidia"; exit 1; }

mkdir -p "$WORK" "$OUT"
cd "$WORK"

echo "== 1/6 Ubuntu source linux-nvidia $UBU_VER"
if ! $GIT rev-parse -q --verify refs/tags/ubuntu-src >/dev/null 2>&1; then
	rm -rf "$SRC"
	apt-get source -q --only-source "linux-nvidia=$UBU_VER"
	$GIT init -q
	$GIT add -A >/dev/null
	$GIT commit -q -m "ubuntu linux-nvidia $UBU_VER"
	$GIT tag ubuntu-src
fi
$GIT reset -q --hard refs/tags/ubuntu-src
$GIT clean -qfdx

echo "== 2/6 Reference patches at ${REF_COMMIT:0:12}"
[ -d ref/.git ] || git clone -q "$REF_REPO" ref
git -C ref fetch -q origin
git -C ref checkout -q "$REF_COMMIT"

echo "== 3/6 Linux $TB_BASE (Thunderbolt base)"
TARBALL=linux-$TB_BASE.tar.xz
[ -f "$TARBALL" ] || curl -fL --retry 3 -o "$TARBALL" "https://cdn.kernel.org/pub/linux/kernel/v7.x/$TARBALL"
echo "$TB_BASE_SHA256  $TARBALL" | sha256sum -c -
rm -rf tb-base && mkdir tb-base
tar -xJf "$TARBALL" -C tb-base --strip-components=1 \
	"linux-$TB_BASE/drivers/thunderbolt" "linux-$TB_BASE/drivers/net/thunderbolt" \
	"linux-$TB_BASE/include/linux/thunderbolt.h"

echo "== 4/6 Apply the series"
apply() { # <patch file> <label>
	patch -d "$SRC" -p1 --forward --no-backup-if-mismatch -s < "$1" ||
		{ echo "FAILED: $2"; exit 1; }
	$GIT add -A
	$GIT commit -q -m "$2"
	echo "  $2"
}
while read -r kind arg; do
	case "$kind" in
	''|'#'*) continue ;;
	ref)   apply "$WORK/ref/$arg" "$(basename "$arg")" ;;
	local) apply "$HERE/patches/$arg" "$arg" ;;
	transplant)
		rm -rf "$SRC/drivers/thunderbolt" "$SRC/drivers/net/thunderbolt"
		cp -a tb-base/drivers/thunderbolt "$SRC/drivers/"
		cp -a tb-base/drivers/net/thunderbolt "$SRC/drivers/net/"
		cp tb-base/include/linux/thunderbolt.h "$SRC/include/linux/"
		$GIT add -A
		$GIT commit -q -m "thunderbolt: subsystem from Linux $TB_BASE"
		echo "  thunderbolt subsystem from Linux $TB_BASE" ;;
	*) echo "unknown series entry: $kind"; exit 1 ;;
	esac
done < "$HERE/series"
[ -z "${PREPARE_ONLY:-}" ] || { echo "PREPARE_ONLY: patched tree in $SRC"; exit 0; }

echo "== 5/6 Config: Ubuntu $UBU_ABI-nvidia + CONFIG_USB4_PLATFORM_NHI=m"
mkdir -p "$BUILD"
cp "$BASE_CONFIG" "$BUILD/.config"
"$SRC/scripts/config" --file "$BUILD/.config" -m USB4_PLATFORM_NHI \
	--set-str SYSTEM_TRUSTED_KEYS "" --set-str SYSTEM_REVOCATION_KEYS "" \
	--set-str LOCALVERSION "" -d LOCALVERSION_AUTO
make -s -C "$SRC" O="$BUILD" olddefconfig
grep -q '^CONFIG_USB4_PLATFORM_NHI=m' "$BUILD/.config"

echo "== 6/6 Build packages (KERNELRELEASE $(make -s -C "$SRC" kernelversion)$LOCALVERSION)"
# Ubuntu 26.04's default install(1) is uutils coreutils; its "install -D" fails when parallel
# dtbs_install jobs create the same directory ("cannot create directory .../amlogic"). Use GNU's
# (/usr/bin/gnuinstall, still shipped) for the build only.
mkdir -p "$WORK/gnubin"
if [ -x /usr/bin/gnuinstall ]; then ln -sf /usr/bin/gnuinstall "$WORK/gnubin/install"; fi
PATH="$WORK/gnubin:$PATH" make -j"$JOBS" -C "$SRC" O="$BUILD" LOCALVERSION="$LOCALVERSION" \
	KDEB_PKGVERSION="$UBU_VER+p16usb4.$PKG_REV" bindeb-pkg
mv "$WORK"/linux-*"$LOCALVERSION"*.deb "$WORK"/linux-libc-dev_*p16usb4*.deb "$OUT"/ 2>/dev/null || true
ls -l "$OUT"
