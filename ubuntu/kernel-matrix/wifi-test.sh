#!/bin/bash
# Wi-Fi test for the mt7925 ADDBA bug.
# The bug showed whenever a TX block-ack session on TID 0 was set up while the chip's
# per-TID sequence counter was 2048 or higher. This walks the counter through its whole
# range (4096) with flood pings and forces a new session after every step, while a
# 1 Hz ping measures loss. Unfixed driver: 40-50 % loss in the upper half and a dialog
# token that counts up by hundreds. Fixed: about one new session per round, no loss.
# Usage: wifi-test.sh <outdir> [rounds=8] [flood count=700]
set -u
OUT=$1; ROUNDS=${2:-8}; FLOOD=${3:-700}
mkdir -p "$OUT"
IF=$(iw dev | awk '$1=="Interface" && $2 !~ /^p2p/ {print $2; exit}')
GW=$(ip -4 route show default dev "$IF" | awk '{print $3; exit}')
AGG=$(sudo sh -c "ls /sys/kernel/debug/ieee80211/phy*/netdev:$IF/stations/*/agg_status" | head -1)
{ echo "kernel $(uname -r)"; echo "if $IF gw $GW"; iw dev "$IF" link; modinfo -F srcversion mt7925_common 2>/dev/null | sed 's/^/mt7925_common srcversion /'; } > "$OUT/wifi-info.txt"
[ -n "$GW" ] && [ -n "$AGG" ] || { echo "no Wi-Fi link" | tee "$OUT/wifi-summary.txt"; exit 1; }
token() { sudo cat "$AGG" | awk '/next dialog_token/ {print $NF}'; }
ping -D -O -i 1 -W 1 "$GW" > "$OUT/wifi-ping.log" 2>&1 &
PING=$!
T0=$(token); echo "start token $T0" > "$OUT/wifi-rounds.txt"
sleep 5
for r in $(seq 1 "$ROUNDS"); do
	sudo ping -f -q -c "$FLOOD" -W 1 "$GW" 2>&1 | grep -E 'transmitted' | sed "s/^/round $r flood: /" >> "$OUT/wifi-rounds.txt"
	echo "tx stop 0" | sudo tee "$AGG" >/dev/null 2>&1
	sleep 20
	echo "round $r token $(token) $(date +%T)" >> "$OUT/wifi-rounds.txt"
done
kill -INT $PING; wait $PING 2>/dev/null
T1=$(token)
python3 - "$OUT/wifi-ping.log" "$T0" "$T1" "$ROUNDS" <<'PY' | tee "$OUT/wifi-summary.txt"
import re, sys
log, t0, t1, rounds = sys.argv[1], int(sys.argv[2], 16), int(sys.argv[3], 16), int(sys.argv[4])
ok = [float(m.group(1)) for m in re.finditer(r"^\[([\d.]+)\] \d+ bytes from", open(log).read(), re.M)]
lost = len(re.findall(r"no answer yet|Unreachable", open(log).read()))
gaps = [round(b - a, 1) for a, b in zip(ok, ok[1:]) if b - a > 2.5]
total = len(ok) + lost
print(f"1 Hz ping: {len(ok)} answered, {lost} lost ({100 * lost / max(total, 1):.1f} %), gaps >2.5 s: {gaps}")
print(f"TX BA sessions: dialog token {t0:#x} -> {t1:#x} = {(t1 - t0) % 256} new sessions in {rounds} forced restarts")
PY
