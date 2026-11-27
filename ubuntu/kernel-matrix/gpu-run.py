#!/usr/bin/env python3
"""gpu-run.py OUTDIR LABEL SECONDS -- CMD...

Run a GPU workload with an nvidia-smi sampler (2 Hz) and a thermal watchdog; adapted from
the GPU load runner of an earlier power study for Ubuntu. The watchdog kills the
workload if the GPU reaches 87 C, any thermal zone reaches 95 C, or the GPU temperature rises
faster than 1 C/s while at 75 C or more. Hard cap 180 s. Writes OUTDIR/LABEL/{smi.csv,
work.log,meta.json,watchdog.log}.
"""
import glob
import json
import os
import signal
import subprocess
import sys
import time

out, lab, secs = sys.argv[1], sys.argv[2], min(float(sys.argv[3]), 180.0)
cmd = sys.argv[sys.argv.index("--") + 1:]
d = os.path.join(out, lab)
os.makedirs(d, exist_ok=True)
Q = ("timestamp,pstate,clocks.sm,clocks.gr,clocks.mem,clocks.max.sm,"
     "clocks_event_reasons.active,power.draw,temperature.gpu,utilization.gpu")


def read(path):
    try:
        return open(path).read().strip()
    except OSError:
        return "?"


def ac():
    for name in ("ADP1", "AC0"):
        v = read(f"/sys/class/power_supply/{name}/online")
        if v != "?":
            return v
    return "?"


def zones():
    r = {}
    for z in glob.glob("/sys/class/thermal/thermal_zone*"):
        try:
            r[read(z + "/type") + ":" + z.rsplit("zone", 1)[1]] = int(read(z + "/temp")) / 1000
        except ValueError:
            pass
    return r


def gtemp():
    try:
        return float(subprocess.run(
            ["nvidia-smi", "--query-gpu=temperature.gpu", "--format=csv,noheader,nounits"],
            capture_output=True, text=True, timeout=5).stdout.strip())
    except (ValueError, subprocess.SubprocessError):
        return None


meta = {"label": lab, "cmd": cmd, "ac_online": ac(), "start": time.time(),
        "uname": os.uname().release, "driver": read("/proc/driver/nvidia/version").split("\n")[0],
        "zones_start": zones(), "platform_profile": read("/sys/firmware/acpi/platform_profile"),
        "battery_status": read("/sys/class/power_supply/BAT1/status")}
smi = subprocess.Popen(["nvidia-smi", f"--query-gpu={Q}", "--format=csv", "-lms", "500"],
                       stdout=open(d + "/smi.csv", "w"))
time.sleep(1)
work = subprocess.Popen(cmd, stdout=open(d + "/work.log", "w"), stderr=subprocess.STDOUT,
                        start_new_session=True)
wd = open(d + "/watchdog.log", "w")
hist, reason, t0 = [], "completed", time.time()
while work.poll() is None:
    t, g, z = time.time(), gtemp(), zones()
    zm = max(z.values()) if z else 0
    if g is not None:
        hist.append((t, g))
    hist = [h for h in hist if t - h[0] <= 2.5]
    slope = ((hist[-1][1] - hist[0][1]) / (hist[-1][0] - hist[0][0])
             if len(hist) > 1 and hist[-1][0] > hist[0][0] else 0)
    wd.write(f"{t:.1f} gpu={g} zmax={zm:.1f} slope={slope:.2f}\n")
    wd.flush()
    kill = None
    if g is not None and g >= 87:
        kill = f"GPU temp {g}"
    elif zm >= 95:
        kill = f"thermal zone {zm}"
    elif g is not None and g >= 75 and slope > 1.0:
        kill = f"GPU rising {slope:.2f} C/s at {g}"
    elif t - t0 > secs + 15:
        kill = "time cap"
    if kill:
        reason = "KILLED: " + kill
        os.killpg(work.pid, signal.SIGKILL)
        break
    time.sleep(0.5)
rc = work.wait()
time.sleep(1)
smi.terminate()
meta.update(end=time.time(), result=reason, exit_code=rc, ac_online_end=ac(), zones_end=zones())
json.dump(meta, open(d + "/meta.json", "w"), indent=1)
print(lab, reason, "exit", rc)
