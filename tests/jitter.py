#!/usr/bin/env python3
# Ukur kelambatan "bangun dari tidur" (indikator desktop terasa lambat). Pakai: jitter.py <detik> <label>
import sys, time
secs, label = float(sys.argv[1]), sys.argv[2]; lat = []; end = time.perf_counter() + secs
while time.perf_counter() < end:
    t = time.perf_counter(); time.sleep(0.01); lat.append((time.perf_counter() - t - 0.01) * 1000)
lat.sort(); n = len(lat)
print(f"  jitter[{label}] p50={lat[n//2]:.1f}ms p99={lat[int(n*0.99)]:.1f}ms maks={lat[-1]:.1f}ms ({n} sampel)")
