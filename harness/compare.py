"""Differential tester and measurement runner.

Run MARS headless (java -jar Mars4_5.jar nc ...) and diff its expansion order,
cells expanded, peak frontier and path against the Python reference.

Run from the repo root (MARS resolves maze paths from the folder it starts in):

  python3 harness/compare.py              correctness: every algorithm on every maze
  python3 harness/compare.py --measure    instruction counts (search only) -> results/instructions.csv

Options:
  --mars PATH        Mars4_5.jar (default: ./Mars4_5.jar, or $MARS_JAR)
  --runner "CMD"     use CMD instead of "java -jar <jar>" to run a .asm file
  --mazes a,b        only these mazes (names in src/mazes, no extension)
  --algos x,y        only these algorithms
  -v                 print every case, not just failures

Correctness runs src/trace.asm, which prints "e <cell>" per expansion and
"p <cell>" per path cell. --measure runs src/measure.asm twice per case, once
normally and once with the "base" argument (setup only), and reports the
difference: the instructions spent searching, excluding loading and setup.

If the Quant Guild reference is in reference/python/ (grid.py, algorithms.py),
correctness mode also checks our Python reference against it for BFS, DFS,
Dijkstra, A* and Greedy on every maze it can represent (no 0-cost cells).
"""

from __future__ import annotations

import argparse
import csv
import os
import shlex
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.join(ROOT, "harness"))
sys.path.insert(0, os.path.join(ROOT, "tools"))

import ref_search as ref  # noqa: E402
from gen_maze import read_bin  # noqa: E402

MAZE_DIR = os.path.join(ROOT, "src", "mazes")
ALL_ALGOS = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs", "dp"]


def cases_for(maze: str, terrain: list[int], algos: list[str]) -> list[tuple[str, int]]:
    """(algorithm, moves) pairs that make sense on this maze."""
    out = []
    zero_one = all(v <= 1 for v in terrain)
    for a in algos:
        if a == "01bfs" and not zero_one:
            continue                 # 0-1 BFS is only correct on 0/1 costs
        out.append((a, 0))
    if "dijkstra" in algos:
        out.append(("dijkstra", 1))  # right/down Dijkstra: the DP head-to-head
    return out


def run_mars(cmd_prefix: list[str], asm: str, args: list[str]) -> tuple[str, int | None]:
    cmd = cmd_prefix + ["nc", "ic", asm, "pa"] + args
    p = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=600)
    out = p.stdout
    # MARS reports assembly/runtime errors as "Error in ..." (stdout by default);
    # our own argument errors start with "error:".
    if p.returncode != 0 or "Error in" in out or "Error in" in p.stderr or out.startswith("error"):
        raise RuntimeError(f"{' '.join(cmd)}\n{out}\n{p.stderr}")
    lines = out.rstrip("\n").split("\n")
    count = None
    if lines and lines[-1].strip().isdigit():
        count = int(lines[-1].strip())
        lines = lines[:-1]
    return "\n".join(lines), count


def parse_trace(text: str) -> dict:
    order, path, summary = [], [], {}
    for line in text.split("\n"):
        line = line.strip()
        if line.startswith("e "):
            order.append(int(line[2:]))
        elif line.startswith("p "):
            path.append(int(line[2:]))
        elif line.startswith("algo="):
            for kv in line.split():
                k, v = kv.split("=", 1)
                summary[k] = int(v) if v.lstrip("-").isdigit() else v
    if not summary:
        raise RuntimeError(f"no summary line in output:\n{text}")
    return dict(order=order, path=path, summary=summary)


def expected(terrain, start, goal, algo, moves) -> ref.Result:
    return ref.search(terrain, start, goal, algo, moves)


def diff(mips: dict, py: ref.Result) -> list[str]:
    problems = []
    s = mips["summary"]
    for key, want in py.summary().items():
        if s.get(key) != want:
            problems.append(f"{key}: mips={s.get(key)} python={want}")
    if mips["order"] != py.order:
        k = next((i for i, (a, b) in enumerate(zip(mips["order"], py.order)) if a != b),
                 min(len(mips["order"]), len(py.order)))
        problems.append(f"expansion order differs at #{k}: mips={mips['order'][k:k + 5]} "
                        f"python={py.order[k:k + 5]}")
    if mips["path"] != py.path:
        problems.append(f"path differs: mips={len(mips['path'])} cells, python={len(py.path)} cells")
    return problems


def quant_guild_check(mazes, verbose) -> int:
    """Compare ref_search against the original Quant Guild code, if present."""
    qg = os.path.join(ROOT, "reference", "python")
    if not (os.path.exists(os.path.join(qg, "algorithms.py")) and os.path.exists(os.path.join(qg, "grid.py"))):
        print("(reference/python/ not found: skipping the Quant Guild cross-check)")
        return 0
    sys.path.insert(0, qg)
    import algorithms as QA  # noqa: E402
    import grid as QG  # noqa: E402

    bad = 0
    for name, (t, s, g) in mazes.items():
        tb = ref.enforce_border(t)
        if any(v == 0 for v in tb):
            continue                 # the reference grid can't hold 0-cost cells
        grid = QG.Grid(rows=32, cols=32, start=(s // 32, s % 32), goal=(g // 32, g % 32))
        for i, v in enumerate(tb):
            if v == ref.WALL:
                grid.walls.add((i // 32, i % 32))
            elif v > 1:
                grid.set_cost((i // 32, i % 32), v)
        for algo in ["bfs", "dfs", "dijkstra", "astar", "greedy"]:
            order, last = [], None
            for st in QA.make_search(algo, grid):
                last = st
                if st.current is not None:
                    order.append(st.current[0] * 32 + st.current[1])
            if last.found:
                order.append(g)      # the goal's own expansion yields current=None
            path = [r * 32 + c for (r, c) in (last.path or [])]
            mine = ref.search(t, s, g, algo)
            same = (order == mine.order and path == mine.path and last.expanded == mine.expanded
                    and last.frontier_max == mine.peak and last.found == (mine.status == "found"))
            if not same:
                bad += 1
                print(f"QUANT GUILD MISMATCH {name} {algo}: expanded {last.expanded}/{mine.expanded} "
                      f"peak {last.frontier_max}/{mine.peak}")
            elif verbose:
                print(f"  ok  quant-guild {name:9s} {algo}")
    print(f"Quant Guild cross-check: {'all agree' if not bad else f'{bad} mismatches'}")
    return bad


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--measure", action="store_true")
    ap.add_argument("--mars", default=os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar")))
    ap.add_argument("--runner")
    ap.add_argument("--mazes")
    ap.add_argument("--algos")
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args(argv)

    if a.runner:
        prefix = shlex.split(a.runner)
    else:
        if not os.path.exists(a.mars):
            print(f"Can't find MARS at {a.mars}. Put Mars4_5.jar in the repo root, "
                  f"set MARS_JAR, or pass --mars.", file=sys.stderr)
            return 2
        prefix = ["java", "-jar", a.mars]

    names = sorted(n[:-4] for n in os.listdir(MAZE_DIR) if n.endswith(".bin"))
    if a.mazes:
        names = [n for n in names if n in a.mazes.split(",")]
    algos = a.algos.split(",") if a.algos else ALL_ALGOS
    mazes = {n: read_bin(os.path.join(MAZE_DIR, n + ".bin")) for n in names}

    if a.measure:
        return measure(prefix, mazes, algos)

    failures = 0
    total = 0
    for name, (t, s, g) in mazes.items():
        rel = os.path.join("src", "mazes", name + ".bin")
        for algo, moves in cases_for(name, t, algos):
            total += 1
            args = [algo, rel] + (["rd"] if moves else [])
            label = f"{name:9s} {algo}{' rd' if moves else ''}"
            try:
                out, _ = run_mars(prefix, "src/trace.asm", args)
                problems = diff(parse_trace(out), expected(t, s, g, algo, moves))
            except Exception as e:  # noqa: BLE001
                problems = [f"run failed: {e}"]
            if problems:
                failures += 1
                print(f"FAIL {label}")
                for p in problems:
                    print(f"     {p}")
            elif a.verbose:
                print(f"  ok {label}")
    print(f"\n{total - failures}/{total} cases match the Python reference")
    try:
        qg_bad = quant_guild_check(mazes, a.verbose)
    except Exception as e:  # noqa: BLE001 - their code, their API; report, don't crash
        print(f"Quant Guild cross-check could not run: {type(e).__name__}: {e}")
        qg_bad = 0
    return 1 if failures or qg_bad else 0


def measure(prefix, mazes, algos) -> int:
    os.makedirs(os.path.join(ROOT, "results"), exist_ok=True)
    out_path = os.path.join(ROOT, "results", "instructions.csv")
    rows = []
    hdr = f"{'maze':9s} {'algorithm':12s} {'status':7s} {'expanded':>8s} {'peak':>5s} " \
          f"{'steps':>5s} {'cost':>5s} {'instr':>9s} {'instr/exp':>9s}"
    print(hdr)
    print("-" * len(hdr))
    for name, (t, s, g) in mazes.items():
        rel = os.path.join("src", "mazes", name + ".bin")
        for algo, moves in cases_for(name, t, algos):
            args = [algo, rel] + (["rd"] if moves else [])
            out, total = run_mars(prefix, "src/measure.asm", args)
            _, base = run_mars(prefix, "src/measure.asm", args + ["base"])
            sm = parse_trace(out)["summary"]
            instr = total - base
            per = instr / sm["expanded"] if sm["expanded"] else 0
            label = algo + (" rd" if moves else "")
            print(f"{name:9s} {label:12s} {sm['status']:7s} {sm['expanded']:8d} {sm['peak']:5d} "
                  f"{sm['steps']:5d} {sm['cost']:5d} {instr:9d} {per:9.1f}")
            rows.append(dict(maze=name, algorithm=label, status=sm["status"], expanded=sm["expanded"],
                             peak_frontier=sm["peak"], path_steps=sm["steps"], path_cost=sm["cost"],
                             search_instructions=instr, instructions_per_expansion=round(per, 1)))
    with open(out_path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"\nwrote {os.path.relpath(out_path, ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
