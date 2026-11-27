#!/bin/bash
# Trace what the kernel does while a Thunderbolt device is hot-unplugged.
# On 7.3.4-p16s the removal takes 30-40 s and pointer and keyboard stall for seconds.
# Run as root. Waits for a Thunderbolt device, writes READY, then records until 50 s after
# the device has gone (or 5 minutes):
#   perf.data      system-wide stack samples (99 Hz)
#   blocked.log    kernel log incl. "sysrq w" dumps of blocked tasks, every 2 s after the unplug
#   cpu.log        per-CPU time split (user/system/irq/softirq/idle), 2 Hz
#   threads.log    busiest threads and all threads in D state, 1 Hz
#   state.log      Thunderbolt/PCI state, 10 Hz
# Usage: tb-unplug-trace.sh <outdir> [seconds after unplug=50]
set -u
OUT=$1; AFTER=${2:-50}
mkdir -p "$OUT"; rm -f "$OUT"/READY "$OUT"/DONE
tbdev() { ls /sys/bus/thunderbolt/devices | grep -E '^[0-9]-[1-9]$' | tr '\n' ','; }
until [ -n "$(tbdev)" ]; do sleep 0.5; done
sleep 8                                    # let the device finish enumerating
START=$(date '+%F %T')
perf record -a -g -F 99 -o "$OUT/perf.data" >/dev/null 2>"$OUT/perf.err" &
PERF=$!
( while :; do
	echo "$(date +%T.%N | cut -c1-12) $(awk '/^cpu[0-9]/ {printf "%s:%s/%s/%s/%s/%s ", $1, $2+$3, $4, $7, $8, $5}' /proc/stat)"
	sleep 0.5
  done > "$OUT/cpu.log" ) &
CPU=$!
( while :; do
	echo "== $(date +%T)"
	ps -eLo pid,tid,psr,pcpu,stat,comm --sort=-pcpu | head -12
	ps -eLo pid,tid,psr,stat,wchan:32,comm | awk '$4 ~ /^D/'
	sleep 1
  done > "$OUT/threads.log" 2>&1 ) &
THR=$!
date +%T > "$OUT/READY"
GONE=
END=$(( $(date +%s) + 300 ))
while [ "$(date +%s)" -lt "$END" ]; do
	d=$(tbdev)
	echo "$(date +%T.%N | cut -c1-12) tb=$d pci=$(ls /sys/bus/pci/devices | wc -l)" >> "$OUT/state.log"
	if [ -z "$d" ] && [ -z "$GONE" ]; then
		GONE=$(date +%s); END=$(( GONE + AFTER ))
		echo "$(date +%T) device gone" >> "$OUT/state.log"
	fi
	if [ -n "$GONE" ] && [ $(( ($(date +%s) - GONE) % 2 )) -eq 0 ]; then
		echo w > /proc/sysrq-trigger
		sleep 0.9
	fi
	sleep 0.1
done
kill -INT $PERF; wait $PERF 2>/dev/null
kill $CPU $THR 2>/dev/null
journalctl -k --no-pager --since "$START" > "$OUT/blocked.log"
chmod -R a+rX "$OUT"
date +%T > "$OUT/DONE"
