#!/bin/bash
# Unattended tests on the running kernel: platform inventory, Wi-Fi
# counter-range test, GPU load in the balanced and performance profiles. Run on battery, the
# GPU results get the suffix -battery and the battery's discharge power is logged. No suspend.
# Usage: test-kernel.sh <matrix dir> [gpu seconds=180]   (180 s as in the #1521 runs;
#        ONLY=gpu skips the Wi-Fi part)
set -u
M=$1; SECS=${2:-180}
HERE=$(cd "$(dirname "$0")" && pwd)
K=$(uname -r); R=$M/results/$K
# the charger and battery are ADP1/BAT1 with the ProArt DKMS module, AC0/BAT0 with the in-tree EC driver
PS=/sys/class/power_supply
AC=$(cat $PS/ADP1/online 2>/dev/null || cat $PS/AC0/online 2>/dev/null)
BAT=$(ls -d $PS/BAT1 $PS/BAT0 2>/dev/null | head -1)
# On battery the results go to separate files (suffix -battery), so they never replace the AC ones.
SFX=; [ "$AC" = 1 ] || SFX=-battery
mkdir -p "$R"
exec > >(tee -a "$R/test.log") 2>&1
echo "== $(date '+%F %T') tests on $K"

{
	echo "kernel: $(uname -a)"
	echo "cmdline: $(cat /proc/cmdline)"
	echo "ac: $AC battery: $(cat "$BAT/capacity" 2>/dev/null)% $(cat "$BAT/status" 2>/dev/null)"
	echo "platform_profile: $(cat /sys/firmware/acpi/platform_profile 2>/dev/null) [$(cat /sys/firmware/acpi/platform_profile_choices 2>/dev/null)]"
	echo "nvidia: $(cat /proc/driver/nvidia/version 2>/dev/null | head -1)"
	echo "nvidia-smi: $(timeout 20 nvidia-smi --query-gpu=name,driver_version,pstate,power.draw --format=csv,noheader 2>&1)"
	echo "dkms: $(dkms status 2>/dev/null | grep "$K" | tr '\n' ';')"
	echo "wifi: $(iw dev 2>/dev/null | awk '$1=="Interface"{print $2}' | tr '\n' ' ') $(timeout 5 nmcli -t -f DEVICE,STATE dev 2>/dev/null | grep '^wl' | tr '\n' ' ')"
	echo "thunderbolt: $(ls /sys/bus/thunderbolt/devices 2>/dev/null | tr '\n' ' ')"
	echo "net: $(ip -br link | awk '$1!="lo"{print $1":"$2}' | tr '\n' ' ')"
	echo "audio cards: $(cat /proc/asound/cards 2>/dev/null | grep -c '^ *[0-9]')"
	echo "input: $(grep -c -i -E 'asus|touchpad|pixa' /proc/bus/input/devices)"
	echo "fans: $(cat /sys/class/hwmon/hwmon*/fan*_input 2>/dev/null | tr '\n' ' ')"
	echo "failed units: $(systemctl --failed --no-legend 2>/dev/null | awk '{print $1}' | tr '\n' ' ')"
	echo "loaded p16 modules: $(lsmod | awk '{print $1}' | grep -E '^(mt7925e|nvidia|thunderbolt|thunderbolt_platform|asus_wmi|asus_nb_wmi|hid_asus|proart|snd_soc_cs35l56)' | tr '\n' ' ')"
} > "$R/inventory$SFX.txt"
sudo dmesg --level=emerg,alert,crit,err > "$R/dmesg-err.txt"
sudo dmesg > "$R/dmesg-boot.txt"
cat "$R/inventory$SFX.txt"

echo "== Wi-Fi"
[ "${ONLY:-wifi}" = wifi ] && "$HERE/wifi-test.sh" "$R"

echo "== GPU"
if ! timeout 20 nvidia-smi >/dev/null 2>&1; then
	echo "GPU test skipped: nvidia-smi fails on this kernel" | tee "$R/gpu-summary$SFX.txt"
else
	: > "$R/gpu-summary$SFX.txt"
	OLD=$(cat /sys/firmware/acpi/platform_profile 2>/dev/null)
	for prof in balanced performance; do
		if [ -w /sys/firmware/acpi/platform_profile ] || [ -e /sys/firmware/acpi/platform_profile ]; then
			echo "$prof" | sudo tee /sys/firmware/acpi/platform_profile >/dev/null 2>&1 || echo "cannot set profile $prof"
		fi
		sleep 20
		( while :; do echo "$(date +%T) $(cat "$BAT/power_now" 2>/dev/null) $(cat "$BAT/status" 2>/dev/null)"; sleep 5; done > "$R/battery-power-$prof$SFX.log" ) &
		BPID=$!
		"$HERE/gpu-run.py" "$R" "gemm-fp32-$prof$SFX" "$SECS" -- "$M/bin/n1xprobe" gemm fp32 "$SECS"
		kill $BPID 2>/dev/null
		"$HERE/gpu-summ.py" "$R/gemm-fp32-$prof$SFX" | tee -a "$R/gpu-summary$SFX.txt"
		[ -z "$SFX" ] || awk '$2 > 0 {s += $2; n++} END {if (n) printf "  battery discharge during run: %.1f W average over %d samples\n", s / n / 1e6, n}' "$R/battery-power-$prof$SFX.log" | tee -a "$R/gpu-summary$SFX.txt"
		sleep 40
	done
	[ -n "$OLD" ] && echo "$OLD" | sudo tee /sys/firmware/acpi/platform_profile >/dev/null 2>&1
	sudo dmesg | grep -i -E 'NVRM|Xid|nvidia' | tail -20 > "$R/gpu-dmesg.txt"
	echo "Xid lines: $(grep -c -i xid "$R/gpu-dmesg.txt")" | tee -a "$R/gpu-summary$SFX.txt"
fi
echo "== $(date '+%F %T') done" 
[ -n "$SFX" ] || touch "$R/DONE"
