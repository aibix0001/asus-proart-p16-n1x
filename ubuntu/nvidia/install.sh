#!/bin/bash
# Switch Ubuntu's NVIDIA 615 to 620.70.06 with the N1X patches, and install CUDA 13.4
#.
#
#  1. NVIDIA's CUDA repo (ubuntu2604/sbsa) via its cuda-keyring package; the driver is pinned
#     to 620.70.06 with nvidia-driver-pinning-620.70.06, so apt never moves it on its own.
#  2. One apt transaction: remove every Ubuntu *-615 NVIDIA package, install the 620 userspace
#     (nvidia-headless-no-dkms-open + GL/decode/encode/extra/fbc + Xorg driver), the kernel
#     module from build-dkms-deb.sh (nvidia-dkms-open-p16) and cuda-toolkit-13-4.
#     NVIDIA's nvidia-driver-open meta package is not used: it requires their prebuilt-core
#     nvidia-dkms-open, which the N1X patches cannot be applied to.
#  3. Checks that DKMS built 620.70.06 for every kernel with headers before you reboot.
#  4. /etc/profile.d/cuda.sh puts /usr/local/cuda/bin on PATH.
#
# Suspend settings come with nvidia-kernel-common 620 (/usr/lib/modprobe.d/nvidia-graphics-
# drivers.conf): NVreg_UseKernelSuspendNotifiers=1, PreserveVideoMemoryAllocations=1,
# EnableS0ixPowerManagement=1.
#
# Remove: apt remove nvidia-dkms-open-p16 nvidia-headless-no-dkms-open nvidia-driver-pinning-620.70.06 ...
#         then install Ubuntu's: proart-p16-linux install/01-kernel.sh + 02-nvidia.sh
# Run with: sudo ubuntu/nvidia/install.sh   (after ubuntu/nvidia/build-dkms-deb.sh); then reboot
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$HERE/out}
VER=620.70.06
CUDA=13-4
REPO_URL=https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2604/sbsa
KEYRING_SHA256=bf74da243be6737d338a8e6f03469eb983825bba7b6dbd0b6d6a6f60229cbb6e

DEB=$(ls "$OUT"/nvidia-dkms-open-p16_"$VER"-*.deb 2>/dev/null | sort -V | tail -1)
[ -n "$DEB" ] || { echo "no nvidia-dkms-open-p16 in $OUT: run build-dkms-deb.sh first"; exit 1; }

echo "== 1/4 NVIDIA CUDA repository"
if ! dpkg -s cuda-keyring >/dev/null 2>&1; then
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	curl -fsSL -o "$tmp/cuda-keyring.deb" "$REPO_URL/cuda-keyring_1.1-1_all.deb"
	echo "$KEYRING_SHA256  $tmp/cuda-keyring.deb" | sha256sum -c -
	dpkg -i "$tmp/cuda-keyring.deb"
fi
apt-get update

echo "== 2/4 Replace NVIDIA 615 with $VER (+ N1X patches), install CUDA $CUDA"
# both exit 1 when nothing matches (e.g. on a re-run), which pipefail would turn into an abort
old=$( { dpkg-query -W -f='${Status} ${Package}\n' '*nvidia*615*' 2>/dev/null || true; } |
	awk '/install ok installed/ {print $4 "-"}')
# leftovers of an earlier plain remove
rc=$( { dpkg -l '*nvidia*615*' 2>/dev/null || true; } | awk '/^rc/ {print $2}')
[ -z "$rc" ] || apt-get purge -y $rc
# --purge: a plain remove leaves 615's /etc/modprobe.d/nvidia-graphics-drivers-kms.conf
# (TemporaryFilePath=/var, competing with 620's /var/tmp) and its nvidia-suspend/resume/
# hibernate service links, which must not run next to NVreg_UseKernelSuspendNotifiers=1.
apt-get install -y --purge "$DEB" "nvidia-driver-pinning-$VER" nvidia-headless-no-dkms-open \
	libnvidia-gl libnvidia-decode libnvidia-encode libnvidia-extra libnvidia-fbc1 \
	xserver-xorg-video-nvidia "cuda-toolkit-$CUDA" $old
# Purging Ubuntu's nvidia-compute-utils-615 deletes the nvidia-persistenced user that NVIDIA's
# nvidia-persistenced also uses; the daemon then fails at boot. Its postinst creates it again.
getent passwd nvidia-persistenced >/dev/null || dpkg-reconfigure nvidia-persistenced

echo "== 3/4 DKMS: $VER for every kernel with headers"
missing=0
for k in /lib/modules/*/build; do
	krel=$(basename "$(dirname "$k")")
	if dkms status -m nvidia -v "$VER" -k "$krel" | grep -q installed; then
		echo "  OK      $krel"
	else
		echo "  MISSING $krel"; missing=1
	fi
done
[ "$missing" = 0 ] || { echo "DKMS did not build $VER for every kernel - do not reboot into those"; exit 1; }

echo "== 4/4 CUDA on PATH"
cat > /etc/profile.d/cuda.sh <<'EOF'
# CUDA toolkit from NVIDIA's repo
export PATH=/usr/local/cuda/bin${PATH:+:$PATH}
EOF
/usr/local/cuda/bin/nvcc --version | tail -2
echo "Done. Reboot to load the $VER modules, then run the CUDA smoke test (README.md)."
