#!/usr/bin/env python3
"""gpu-summ.py RUNDIR: one-line summary of a gpu-run.py run.

Splits the run into the first 15 s and the rest, because the N1x GPU draws a short burst
before it settles on its power budget (NVIDIA open-gpu-kernel-modules#1521).
"""
import csv
import json
import re
import sys

d = sys.argv[1]
meta = json.load(open(d + "/meta.json"))
rows = list(csv.reader(open(d + "/smi.csv"), skipinitialspace=True))[1:]


def num(s):
    m = re.match(r"[-\d.]+", s)
    return float(m.group()) if m else None


def avg(xs):
    xs = [x for x in xs if x is not None]
    return sum(xs) / len(xs) if xs else float("nan")


busy = [r for r in rows if len(r) >= 10 and (num(r[9]) or 0) > 50]
head, tail = busy[:30], busy[30:]
gf = [float(m.group(1)) for m in re.finditer(r"GFLOPs=([\d.]+)", open(d + "/work.log").read())]
reasons = sorted({r[6] for r in busy})
print(f"{meta['label']}: {meta['result']} ac={meta['ac_online']} profile={meta['platform_profile']} "
      f"first15s {avg([num(r[7]) for r in head]):.1f} W {avg([num(r[2]) for r in head]):.0f} MHz | "
      f"rest {avg([num(r[7]) for r in tail]):.1f} W {avg([num(r[2]) for r in tail]):.0f} MHz "
      f"min {min([num(r[2]) for r in tail] or [0]):.0f} MHz | "
      f"TFLOP/s first15 {avg(gf[:14]) / 1000:.1f} rest {avg(gf[14:]) / 1000:.1f} min {min(gf[14:] or [0]) / 1000:.1f} | "
      f"pstates {sorted({r[1] for r in busy})} reasons {reasons} maxT {max([num(r[8]) for r in busy] or [0]):.0f} C")
