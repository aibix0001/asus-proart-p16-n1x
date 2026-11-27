#!/usr/bin/env python3
"""tb-state-record.py OUTFILE [SECONDS=600]

Record Thunderbolt, PCI and network state and the latency of simple system queries twice per
second. Used to compare how kernels handle plugging and unplugging a
Thunderbolt enclosure: how long the removal takes and whether the system stalls meanwhile.
"""
import glob
import os
import sys
import time

out = open(sys.argv[1], "w")
end = time.time() + (float(sys.argv[2]) if len(sys.argv) > 2 else 600)


def timed(fn):
    t = time.monotonic()
    try:
        r = fn()
    except OSError:
        r = "ERR"
    return r, (time.monotonic() - t) * 1000


while time.time() < end:
    t0 = time.time()
    tb, d1 = timed(lambda: ",".join(sorted(
        x for x in os.listdir("/sys/bus/thunderbolt/devices")
        if x[0].isdigit() and x[-1] != "0" and ":" not in x)))
    pci, d2 = timed(lambda: len(os.listdir("/sys/bus/pci/devices")))
    net, d3 = timed(lambda: ",".join(
        f"{os.path.basename(p)}={open(p + '/operstate').read().strip()}"
        for p in sorted(glob.glob("/sys/class/net/en*"))))
    load = open("/proc/loadavg").read().split()[0]
    cpu, d4 = timed(lambda: sum(i * i for i in range(200000)) and "ok")
    out.write(f"{time.strftime('%H:%M:%S')}.{int(t0 % 1 * 1000):03d} tb={tb} pci={pci} net={net} "
              f"load={load} ms: tb={d1:.0f} pci={d2:.0f} net={d3:.0f} cpu={d4:.0f}\n")
    out.flush()
    time.sleep(0.5)
