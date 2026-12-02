"""Stump the search, played by a greedy adversary: how much worse can 30 walls make each algorithm?

  python3 harness/stump.py              all of ALGOS on every maze -> results/stump.csv
  python3 harness/stump.py --save-mazes [DIR]   also keep each worst-case maze as DIR/<maze>_<algo>.bin
                                        (default src/mazes/stumped), for compare.py --mazedir DIR
  python3 harness/stump.py --verify     also re-run each final maze in MARS (src/trace.asm)

Big-O is a worst-case bound; the game asks players to build worst cases. This plays the
game the greedy way: add one wall at a time, each time the wall that raises the game's
score the most (the run's work, expanded + 2 x path steps, minus the baseline's work),
keeping the goal reachable, using the same rules as game.asm (only cells that were open, never the start or goal, at most 30).
Greedy isn't optimal, so these are lower bounds on how stumpable each algorithm is.
Candidates each round are the cells the current search expanded (a wall anywhere else
can't change what it does until it reaches that cell... except by blocking it, which
only shrinks the search).

The search is harness/ref_search.py, which matches the MIPS cell for cell
(compare.py), and --verify checks the final mazes in MARS anyway.
"""
from __future__ import annotations

import argparse
import csv
import os
import struct
import subprocess
import sys
import tempfile

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.join(ROOT, "harness"))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import ref_search as ref  # noqa: E402
from gen_maze import read_bin  # noqa: E402

WALLS = 30
STEP_PTS = 2
ALGOS = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs"]
MAZES = ["empty", "open", "loops", "weighted", "zero_one"]


def applies(algo, terrain) -> bool:
    """0-1 BFS is only correct when every cost is 0 or 1 (compare.py skips it the same way)."""
    return algo != "01bfs" or all(v <= 1 for v in terrain)


def work(r) -> int:
    return r.expanded + STEP_PTS * r.steps if r.status == "found" else -1


def stump(terrain, start, goal, algo):
    t = ref.enforce_border(terrain)
    base = ref.search(t, start, goal, algo)
    cur, walls = base, []
    for _ in range(WALLS):
        best, best_cell = None, None
        for c in cur.order:                          # cells this search expanded
            if c in (start, goal) or t[c] == ref.WALL:
                continue
            old = t[c]
            t[c] = ref.WALL
            r = ref.search(t, start, goal, algo)
            t[c] = old
            if r.status == "found" and (best is None or work(r) > work(best)):
                best, best_cell = r, c
        if best is None or work(best) <= work(cur):
            break                                    # no single wall helps any more
        t[best_cell] = ref.WALL
        walls.append(best_cell)
        cur = best
    return base, cur, walls, t


def verify(t, start, goal, algo, want) -> bool:
    mars = os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar"))
    with tempfile.NamedTemporaryFile(suffix=".bin", delete=False, dir=ROOT) as f:
        f.write(struct.pack("<1026i", *t, start, goal))
        path = f.name
    try:
        out = subprocess.run(["java", "-Djava.awt.headless=true", "-jar", mars, "nc", "src/trace.asm",
                              "pa", algo, os.path.relpath(path, ROOT)], cwd=ROOT,
                             capture_output=True, text=True).stdout
    finally:
        os.unlink(path)
    line = next(l for l in out.splitlines() if l.startswith("algo="))
    kv = dict(x.split("=", 1) for x in line.split())
    return int(kv["expanded"]) == want.expanded and int(kv["steps"]) == want.steps


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--mazes", default=",".join(MAZES))
    ap.add_argument("--algos", default=",".join(ALGOS))
    ap.add_argument("--save-mazes", nargs="?", const=os.path.join(ROOT, "src", "mazes", "stumped"),
                    metavar="DIR")
    a = ap.parse_args()
    rows = []
    print(f"{'maze':9s} {'algorithm':9s} {'walls':>5s} {'expanded':>15s} {'steps':>11s} {'game score':>10s} {'x expanded':>10s}")
    for maze in a.mazes.split(","):
        terrain, start, goal = read_bin(os.path.join(ROOT, "src", "mazes", maze + ".bin"))
        for algo in a.algos.split(","):
            if not applies(algo, terrain):
                continue
            base, best, walls, t = stump(terrain, start, goal, algo)
            if a.save_mazes:
                os.makedirs(a.save_mazes, exist_ok=True)
                with open(os.path.join(a.save_mazes, f"{maze}_{algo}.bin"), "wb") as f:
                    f.write(struct.pack("<1026i", *t, start, goal))
            ok = verify(t, start, goal, algo, best) if a.verify else None
            ratio = best.expanded / base.expanded
            print(f"{maze:9s} {algo:9s} {len(walls):5d} {base.expanded:6d} -> {best.expanded:5d} "
                  f"{base.steps:4d} -> {best.steps:4d} {work(best) - work(base):+10d} {ratio:9.2f}x"
                  + ("" if ok is None else ("  MARS agrees" if ok else "  MARS DISAGREES")))
            rows.append(dict(maze=maze, algorithm=algo, walls=len(walls),
                             base_expanded=base.expanded, base_steps=base.steps, base_work=work(base),
                             expanded=best.expanded, steps=best.steps, work=work(best),
                             score=work(best) - work(base), expanded_ratio=round(ratio, 2),
                             mars_checked="" if ok is None else ok, wall_cells=" ".join(map(str, walls))))
    os.makedirs(os.path.join(ROOT, "results"), exist_ok=True)
    out = os.path.join(ROOT, "results", "stump.csv")
    with open(out, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"\nwrote {os.path.relpath(out, ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
