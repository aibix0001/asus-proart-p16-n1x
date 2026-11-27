#!/bin/bash
# Experiment switch for sleep power on the P16.
# The N1x firmware leaves ASPM and the L1 substates off on every PCIe link. Kernel patch 1024
# turns ASPM L1 and PCI-PM L1.1/L1.2 on for NVMe links, because a link without L1.2 keeps
# CLKREQ# asserted while its device is in D3hot and the SoC then cannot reach its deepest sleep
# state. The Wi-Fi (MT7925) and SD reader (GL9767) links are left as the firmware set them.
#
# "on" gives those links the same setting as the NVMe links: ASPM L1 + PCI-PM L1.1/L1.2, and
# nothing else (no L0s, no ASPM L1.1/L1.2). How: the per-link sysfs switches only block or
# unblock a state; what is enabled comes from the global policy. So every state that must stay
# off is blocked on every link first, then the policy is set to "powersupersave" (= everything
# that is capable and not blocked).
# If the default gateway stops answering within 30 s, "on" reverts by itself.
# Not persistent: gone after a reboot. The state is written to /run/p16-sleep-tag for the
# sleep hook.
# "on nvme" touches only the NVMe links: for kernels without patch 1024 (the Ubuntu-based default
# kernel), where the machine otherwise draws about 7 W asleep.
# Usage: sudo link-pm.sh status | on [nvme] [wifi] [sd] | off
set -euo pipefail
declare -A DEV=([wifi]=0009:01:00.0 [sd]=0006:01:00.0)
POLICY=/sys/module/pcie_aspm/parameters/policy
show() {
	for l in /sys/bus/pci/devices/*/link; do
		d=$(basename "$(dirname "$l")")
		printf '%s %-34s' "$d" "$(lspci -s "$d" | cut -d' ' -f2- | cut -c1-34)"
		for f in l0s_aspm l1_aspm l1_1_aspm l1_2_aspm l1_1_pcipm l1_2_pcipm; do
			[ -e "$l/$f" ] && printf ' %s=%s' "${f/_aspm/}" "$(cat "$l/$f")"
		done
		echo
	done
	echo "policy: $(cat $POLICY)   tag: $(cat /run/p16-sleep-tag 2>/dev/null || echo -)"
}
block_all() { # block every state on every link
	for l in /sys/bus/pci/devices/*/link; do
		for f in l0s_aspm l1_1_aspm l1_2_aspm l1_1_pcipm l1_2_pcipm l1_aspm; do
			[ -e "$l/$f" ] && echo 0 > "$l/$f" 2>/dev/null || true
		done
	done
}
allow() { # <device>: ASPM L1 + PCI-PM L1.1/L1.2
	local l=/sys/bus/pci/devices/$1/link
	for f in l1_aspm l1_1_pcipm l1_2_pcipm; do [ -e "$l/$f" ] && echo 1 > "$l/$f"; done
}
case "${1:-status}" in
status) show ;;
on)	shift; [ $# -gt 0 ] || set -- wifi sd
	echo default > $POLICY
	block_all
	for l in /sys/bus/pci/devices/*/link; do   # NVMe links keep what patch 1024 gave them
		d=$(basename "$(dirname "$l")")
		[ "$(cat /sys/bus/pci/devices/$d/class)" = 0x010802 ] && allow "$d"
	done
	for n in "$@"; do [ "$n" = nvme ] || allow "${DEV[$n]}"; done
	echo powersupersave > $POLICY
	echo "l1ss-$(IFS=+; echo "$*")" > /run/p16-sleep-tag
	gw=$(ip route | awk '/default/ {print $3; exit}')
	ok=0; for i in $(seq 1 10); do sleep 3; ping -c 1 -W 2 -q "$gw" >/dev/null 2>&1 && ok=$((ok + 1)); done
	if [ "$ok" -lt 8 ]; then
		echo "gateway answered only $ok of 10 pings: reverting"
		"$0" off; exit 1
	fi
	echo "gateway answered $ok of 10 pings"
	show ;;
off)	echo default > $POLICY
	for l in /sys/bus/pci/devices/*/link; do   # unblock everything; "default" enables only what was on at boot
		for f in l0s_aspm l1_aspm l1_1_aspm l1_2_aspm l1_1_pcipm l1_2_pcipm; do
			[ -e "$l/$f" ] && echo 1 > "$l/$f" 2>/dev/null || true
		done
	done
	rm -f /run/p16-sleep-tag; show ;;
*)	echo "usage: $0 status | on [nvme] [wifi] [sd] | off"; exit 1 ;;
esac
