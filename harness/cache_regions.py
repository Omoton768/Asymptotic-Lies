"""Where do a run's data cache misses go? Breaks accesses and misses down by data label.

Run from the repo root (needs harness/build/MarsCache.class: run compare.py --measure --cache once,
and the MARS jar in $MARS_JAR or ./Mars4_5.jar):

  python3 harness/cache_regions.py 8,4,1 dp src/mazes/empty.bin

The cache is blocks,wordsPerBlock,blocksPerSet (LRU), as in compare.py's CACHES. Like the
measurements, every number is the full run minus a "base" run (setup only).
"""
import os
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
JAR = os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar"))
CP = JAR + os.pathsep + os.path.join(ROOT, "harness", "build")


def run(args):
    out = subprocess.run(["java", "-Djava.awt.headless=true", "-cp", CP, "MarsCache", "-r",
                          "-c", sys.argv[1], "src/measure.asm", "pa"] + args,
                         cwd=ROOT, capture_output=True, text=True).stdout
    r = {}
    for line in out.splitlines():
        if line.startswith("region="):
            kv = dict(x.split("=", 1) for x in line.split())
            r[kv["region"]] = (int(kv["accesses"]), int(kv["misses"]))
    return r


if len(sys.argv) < 3:
    sys.exit(__doc__)
args = sys.argv[2:]
f, b = run(args), run(args+["base"])
rows = [(k, f[k][0]-b.get(k,(0,0))[0], f[k][1]-b.get(k,(0,0))[1]) for k in f]
rows = [r for r in rows if r[1]]
ta = sum(r[1] for r in rows); tm = sum(r[2] for r in rows)
print(f"{' '.join(args)}  cache {sys.argv[1]}: {ta} accesses, {tm} misses, hit {100*(ta-tm)/ta:.1f}%")
for k,a,m in sorted(rows, key=lambda r:-r[2]):
    print(f"  {k:14s} acc {a:7d} ({100*a/ta:4.1f}%)  miss {m:6d} ({100*m/tm:4.1f}% of misses)  hit {100*(a-m)/a if a else 0:5.1f}%")
