#!/bin/bash
# Build nvidia-dkms-open-p16: NVIDIA 620.70.06 open kernel modules with the N1X patches
# as a DKMS .deb for Ubuntu.
#
# NVIDIA's own nvidia-dkms-open (CUDA repo) ships the RM and modeset cores precompiled
# (nv-kernel.o_binary, nv-modeset-kernel.o_binary), and patches 0003-0008/0010 change exactly
# those cores. So this packages the full NVIDIA-kernel-module-source tarball, patched, as the
# Omarchy PKGBUILD does (ubuntu/nvidia/patches/), and DKMS builds the cores
# from source. 0010 is the suspend fix: 620 marks GB20B/GB20C (the N1X GPU) power-management-
# unsupported, so every suspend aborts with "NVRM: PM suspend notifier failed: 0x56".
#
# Output: $OUT/nvidia-dkms-open-p16_620.70.06-1+p16.<rev>_arm64.deb
# Usage: ubuntu/nvidia/build-dkms-deb.sh   (WORK=... OUT=... to override)
set -euo pipefail

VER=620.70.06
REV=7                                   # bump when the patch set changes
SRC_SHA512=fcf9d9640fe8d0a282e92471371dd35ab5b78d0ee40388e32a9c23211d52d793dbee5228599c22e6d5939169f3ce5b9854cea060e05e5262b9cebb865ad33df3

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
PATCHES=$HERE/patches
WORK=${WORK:-$HERE/work}
OUT=${OUT:-$HERE/out}
TARBALL=NVIDIA-kernel-module-source-$VER.tar.xz
PKG=nvidia-dkms-open-p16
DEBVER=$VER-1+p16.$REV
ROOT=$WORK/pkg

mkdir -p "$WORK" "$OUT"
cd "$WORK"

echo "== 1/4 Source $TARBALL"
[ -f "$TARBALL" ] || curl -fL --retry 3 -o "$TARBALL" "https://download.nvidia.com/XFree86/NVIDIA-kernel-module-source/$TARBALL"
echo "$SRC_SHA512  $TARBALL" | sha512sum -c -
rm -rf src && mkdir src
tar -xJf "$TARBALL" -C src --strip-components=1

echo "== 2/4 Patches 0003-0010, 0013, 0014"
for p in "$PATCHES"/00*.patch; do
	patch -d src -p1 --batch --forward --no-backup-if-mismatch -s < "$p"
	echo "  $(basename "$p")"
done
# Not part of the Omarchy patch set: two compile fixes for Linux 7.4, guarded by the kernel
# version, so DKMS can build for every installed kernel (a failed build for one kernel leaves
# the package half-configured).
patch -d src -p1 --batch --forward --no-backup-if-mismatch -s < "$REPO/ubuntu/kernel-matrix/nvidia-0011-build-on-linux-7.4.patch"
echo "  nvidia-0011-build-on-linux-7.4.patch"
grep -q '0x00002001UL) )) /\* ChipHal: GH100 | GB100 | GB102 | GB110 | GB112 | GR100' \
	src/src/nvidia/generated/g_gpu_nvoc.c || { echo "0010 not in effect"; exit 1; }

echo "== 3/4 dkms.conf (as the Omarchy PKGBUILD)"
conf=src/kernel-open/dkms.conf
sed -i "s/__VERSION_STRING/$VER/; s/__JOBS/\`nproc\`/; s/__EXCLUDE_MODULES//; s/__DKMS_MODULES//" "$conf"
sed -i 's/NV_EXCLUDE_BUILD_MODULES/IGNORE_PREEMPT_RT_PRESENCE=1 NV_EXCLUDE_BUILD_MODULES/' "$conf"
i=0
for m in nvidia nvidia-uvm nvidia-modeset nvidia-drm nvidia-peermem; do
	printf 'BUILT_MODULE_NAME[%d]="%s"\nBUILT_MODULE_LOCATION[%d]="kernel-open"\nDEST_MODULE_LOCATION[%d]="/kernel/drivers/video"\n' \
		$i $m $i $i >> "$conf"
	i=$((i + 1))
done
mv "$conf" src/dkms.conf

echo "== 4/4 Package $PKG $DEBVER"
rm -rf "$ROOT"
mkdir -p "$ROOT/DEBIAN" "$ROOT/usr/src" "$ROOT/usr/share/doc/$PKG"
cp -a src "$ROOT/usr/src/nvidia-$VER"
install -m 644 src/COPYING "$ROOT/usr/share/doc/$PKG/copyright"
cat > "$ROOT/DEBIAN/control" <<EOF
Package: $PKG
Version: $DEBVER
Architecture: $(dpkg --print-architecture)
Maintainer: asus-proart-p16-n1x <noreply@localhost>
Depends: dkms (>= 3.1.8), nvidia-kernel-common (= $VER-1ubuntu1)
Provides: nvidia-dkms-kernel
Conflicts: nvidia-dkms-kernel, nvidia-dkms-open
Replaces: nvidia-dkms-open, nvidia-kernel-source-open
Section: kernel
Priority: optional
Description: NVIDIA $VER open kernel modules (DKMS) with the N1X patches
 Full NVIDIA-kernel-module-source $VER, built from source by DKMS, with
 Patches 0003-0010, 0013 and 0014 for the NVIDIA N1X (ASUS ProArt P16):
 OLED brightness over AUX, USB4 dock displays, DP link retraining, an nvkms
 leak fix, USB-C connector type, suspend on GB20B/GB20C (0010), no DSC on
 an MST link when the mode fits without it (0013), a retry when a dock trained
 a too small link to a monitor (0014), and the
 build fixes for Linux 7.4.
EOF
cat > "$ROOT/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
[ "\$1" = configure ] && /usr/lib/dkms/common.postinst nvidia $VER "" "" "\$2"
exit 0
EOF
cat > "$ROOT/DEBIAN/prerm" <<EOF
#!/bin/sh
set -e
case "\$1" in remove|upgrade|deconfigure)
	dkms remove -m nvidia -v $VER --all >/dev/null 2>&1 || true ;;
esac
exit 0
EOF
chmod 755 "$ROOT/DEBIAN/postinst" "$ROOT/DEBIAN/prerm"
dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$OUT/${PKG}_${DEBVER}_$(dpkg --print-architecture).deb"
ls -l "$OUT"
