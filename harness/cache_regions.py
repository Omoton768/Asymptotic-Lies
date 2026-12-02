"""Where do a run's data cache misses go? Breaks accesses and misses down by data label.

Run from the repo root (needs harness/build/MarsCache.class: run compare.py --measure --cache once,
and the MARS jar in $MARS_JAR or ./Mars4_5.jar):

  python3 harness/cache_regions.py 8,4,1 dp src/mazes/empty.bin
  python3 harness/cache_regions.py 8,4,1 dijkstra src/mazes/weighted.bin --asm src/measure_pk.asm
  python3 harness/cache_regions.py 8,4,1 bfs src/mazes/open.bin --diff src/measure_pad.asm src/measure_pk.asm

The cache is blocks,wordsPerBlock,blocksPerSet (LRU), as in compare.py's CACHES. --asm picks the
build (default src/measure.asm). --diff A B prints the two builds side by side, one row per label
(labels that exist in only one build show "-" for the other), so you can see, say, the misses on
gscore, parent and closed in one build turn into misses on pk_cells in the other.

Like the measurements, every number is the full run minus a "base" run (setup only). A label owns
every address from it up to the next label; everything from 0x7F000000 up is the stack.
"""
import argparse
import os
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
JAR = os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar"))
CP = JAR + os.pathsep + os.path.join(ROOT, "harness", "build")


def run(cache, asm, args):
    out = subprocess.run(["java", "-Djava.awt.headless=true", "-cp", CP, "MarsCache", "-r",
                          "-c", cache, asm, "pa"] + args,
                         cwd=ROOT, capture_output=True, text=True).stdout
    if "Error in" in out:
        sys.exit(f"MARS failed on {asm} {' '.join(args)}:\n{out}")
    r = {}
    for line in out.splitlines():
        if line.startswith("region="):
            kv = dict(x.split("=", 1) for x in line.split())
            r[kv["region"]] = (int(kv["accesses"]), int(kv["misses"]))
    return r


def regions(cache, asm, args):
    """{label: (accesses, misses)} for the search alone (full run - base run)."""
    f, b = run(cache, asm, args), run(cache, asm, args + ["base"])
    rows = {k: (f[k][0] - b.get(k, (0, 0))[0], f[k][1] - b.get(k, (0, 0))[1]) for k in f}
    return {k: v for k, v in rows.items() if v[0] > 0}   # report-time strings can come out negative


def show(title, rows):
    ta = sum(a for a, _ in rows.values())
    tm = sum(m for _, m in rows.values())
    print(f"{title}: {ta} accesses, {tm} misses, hit {100 * (ta - tm) / ta:.1f}%")
    for k, (a, m) in sorted(rows.items(), key=lambda kv: -kv[1][1]):
        print(f"  {k:14s} acc {a:7d} ({100 * a / ta:4.1f}%)  miss {m:6d} "
              f"({100 * m / tm if tm else 0:4.1f}% of misses)  hit {100 * (a - m) / a if a else 0:5.1f}%")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("cache", help="blocks,wordsPerBlock,blocksPerSet, e.g. 8,4,1")
    ap.add_argument("algo")
    ap.add_argument("maze", help="a .bin maze, e.g. src/mazes/empty.bin")
    ap.add_argument("--asm", default="src/measure.asm")
    ap.add_argument("--diff", nargs=2, metavar=("ASM_A", "ASM_B"))
    a = ap.parse_args()
    args = [a.algo, a.maze]
    if not a.diff:
        show(f"{a.asm} {' '.join(args)}  cache {a.cache}", regions(a.cache, a.asm, args))
        return
    ra, rb = (regions(a.cache, asm, args) for asm in a.diff)
    na, nb = (os.path.basename(x) for x in a.diff)
    print(f"{' '.join(args)}  cache {a.cache}")
    print(f"  {'label':14s} {na + ' acc':>18s} {'miss':>7s}   {nb + ' acc':>18s} {'miss':>7s}")
    keys = sorted(set(ra) | set(rb), key=lambda k: -max(ra.get(k, (0, 0))[1], rb.get(k, (0, 0))[1]))
    for k in keys:
        fa = ra.get(k)
        fb = rb.get(k)
        sa = f"{fa[0]:18d} {fa[1]:7d}" if fa else f"{'-':>18s} {'-':>7s}"
        sb = f"{fb[0]:18d} {fb[1]:7d}" if fb else f"{'-':>18s} {'-':>7s}"
        print(f"  {k:14s} {sa}   {sb}")
    for name, r in ((na, ra), (nb, rb)):
        ta = sum(x for x, _ in r.values())
        tm = sum(m for _, m in r.values())
        print(f"  total {name}: {ta} accesses, {tm} misses, hit {100 * (ta - tm) / ta:.1f}%")


if __name__ == "__main__":
    main()
