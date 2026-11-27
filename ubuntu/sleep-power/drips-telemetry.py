#!/usr/bin/env python3
# Reads the N1x firmware's idle counters (SYSRAM 0x12F000) and the last DRIPS record
# (telemetry page 0x130000). Read-only; needs root. Field meanings are partly inferred.
import mmap, os, struct
fd = os.open("/dev/mem", os.O_RDONLY | os.O_SYNC)
m = mmap.mmap(fd, 0x2000, mmap.MAP_SHARED, mmap.PROT_READ, offset=0x12F000)
q = lambda o: struct.unpack_from("<Q", m, o)[0]
w = lambda o: struct.unpack_from("<I", m, o)[0]
for n, o in (("DSUOFF-a", 0x160), ("DSUOFF-b", 0x170), ("PGKSL", 0x180), ("PGKLL", 0x190), ("DRIPS", 0x1A0)):
    print(f"{n:9s} residency {q(o)/1e9:10.1f} s  usage {q(o+8)}")
t = 0x1000
idx, cnt = w(t + 0x400), w(t + 0x404)
r = t + 0x430 + idx * 0x190          # ring of 7 records, 0x190 bytes each
print(f"telemetry: index {idx} drips_count {cnt} | last record: wake {w(r):#010x} "
      f"duration {w(r+4)/32768:.1f} s flags {w(r+0x34):#x} {w(r+0x38):#x} {w(r+0x3c):#x}")
