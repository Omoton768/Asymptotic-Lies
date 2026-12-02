"""Differential tester and measurement runner.

Run MARS headless (java -jar Mars4_5.jar nc ...) and diff its expansion order,
cells expanded, peak frontier and path against the Python reference.

Run from the repo root (MARS resolves maze paths from the folder it starts in):

  python3 harness/compare.py              correctness: every algorithm on every maze
  python3 harness/compare.py --measure    instruction counts (search only) -> results/instructions.csv
  python3 harness/compare.py --measure --cache   ... plus data cache hit rates (headless, harness/MarsCache.java)
                                          and the batched build (src/measure_batch.asm) beside the normal one
  python3 harness/compare.py --sweep      hit rate vs cache size, 128 B to 4 KB -> results/cache_sweep.csv

Options:
  --mars PATH        Mars4_5.jar (default: ./Mars4_5.jar, or $MARS_JAR)
  --runner "CMD"     use CMD instead of "java -jar <jar>" to run a .asm file
  --mazes a,b        only these mazes (names in src/mazes, no extension)
  --algos x,y        only these algorithms
  --cache            with --measure: also simulate data caches (see CACHES below)
  --sweep            cache-size sweep (see SWEEP below)
  --trace ASM        correctness: run this trace build instead of src/trace.asm
                     (e.g. src/trace_dial.asm: every optimization rung has a trace twin)
  --build ASM        --measure / --sweep: measure this build instead of src/measure.asm
  --mazedir DIR      use the .bin mazes in DIR instead of src/mazes (e.g. random stress mazes)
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

# Data caches for --cache, as (blocks, words per block, blocks per set), LRU.
# The first is MARS's Data Cache Simulator default (direct mapped, 128 bytes);
# the second is a 1 KB 4-way set-associative cache.
CACHES = [(8, 4, 1), (64, 4, 4)]
# --sweep: 4-word blocks, 128 B to 4 KB, direct mapped and 4-way.
SWEEP = [(b, 4, k) for k in (1, 4) for b in (8, 16, 32, 64, 128, 256)]
SWEEP_ALGOS = ["bfs", "dfs", "dijkstra", "astar", "greedy", "dp"]
# -Djava.awt.headless=true: without it, java can hang on macOS trying to reach
# the window server when there is none (e.g. under a sandbox or over ssh).
JAVA = ["java", "-Djava.awt.headless=true"]


def maze_arg(name: str) -> str:
    """The maze path to pass to MARS (which runs in the repo root)."""
    path = os.path.join(MAZE_DIR, name + ".bin")
    rel = os.path.relpath(path, ROOT)
    return path if rel.startswith("..") else rel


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
    if (p.returncode != 0 or "Error in" in out or "Error in" in p.stderr or out.startswith("error")
            or "GUARD FAILED" in out):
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


def graph_size(terrain, start, goal, moves) -> dict:
    """V, E, H, R exactly as srch_graph computes them (see search.asm)."""
    t = ref.enforce_border(terrain)
    offs = ref.neighbor_offsets(moves)
    v = sum(1 for x in t if x != ref.WALL)
    e = sum(1 for i, x in enumerate(t) if x != ref.WALL for o in offs if t[i + o] != ref.WALL)
    h = (e + 1).bit_length() - 1
    dr, dc = goal // 32 - start // 32, goal % 32 - start % 32
    r = (dr + 1) * (dc + 1) if dr >= 0 and dc >= 0 else 0
    return dict(v=v, e=e, h=h, r=r)


def work_bound(algo: str, g: dict) -> int:
    """Upper bound on pops + scans + sifts (the panel shows the same number).

    scans <= E: a move is looked at once, when the cell it starts from is expanded.
    BFS:   each cell is pushed at most once, so pops <= V.            bound V + E
    DFS, 0-1 BFS: every push but the start's follows a scan, so
           pops <= pushes <= E + 1.                                     bound 2E + 1
    heap:  same pops, plus each push and pop moves an entry at most H
           levels in a heap of at most E + 1 entries.                  bound 2E + 1 + 2(E + 1)H
    DP:    sweeps the start-goal rectangle once.                        bound R
    """
    v, e, h, r = g["v"], g["e"], g["h"], g["r"]
    if algo == "bfs":
        return v + e
    if algo in ("dfs", "01bfs"):
        return 2 * e + 1
    if algo in ("dijkstra", "astar", "greedy"):
        return 2 * e + 1 + 2 * (e + 1) * h
    return r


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
    global MAZE_DIR
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--measure", action="store_true")
    ap.add_argument("--mars", default=os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar")))
    ap.add_argument("--runner")
    ap.add_argument("--mazes")
    ap.add_argument("--algos")
    ap.add_argument("--cache", action="store_true")
    ap.add_argument("--sweep", action="store_true")
    ap.add_argument("--trace", default="src/trace.asm")
    ap.add_argument("--mazedir", default=MAZE_DIR)
    ap.add_argument("--build", default="src/measure.asm")
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args(argv)

    if a.runner:
        prefix = shlex.split(a.runner)
    else:
        if not os.path.exists(a.mars):
            print(f"Can't find MARS at {a.mars}. Put Mars4_5.jar in the repo root, "
                  f"set MARS_JAR, or pass --mars.", file=sys.stderr)
            return 2
        prefix = JAVA + ["-jar", a.mars]

    MAZE_DIR = os.path.abspath(a.mazedir)
    names = sorted(n[:-4] for n in os.listdir(MAZE_DIR) if n.endswith(".bin"))
    if a.mazes:
        names = [n for n in names if n in a.mazes.split(",")]
    algos = a.algos.split(",") if a.algos else ALL_ALGOS
    mazes = {n: read_bin(os.path.join(MAZE_DIR, n + ".bin")) for n in names}

    if a.sweep:
        cmd = build_cache_runner(a.mars, SWEEP)
        return sweep(cmd, mazes, a.build) if cmd else 2
    if a.measure:
        cache_cmd = build_cache_runner(a.mars) if a.cache else None
        if a.cache and cache_cmd is None:
            return 2
        return measure(prefix, mazes, algos, cache_cmd, a.build)

    failures = 0
    total = 0
    for name, (t, s, g) in mazes.items():
        rel = maze_arg(name)
        for algo, moves in cases_for(name, t, algos):
            total += 1
            args = [algo, rel] + (["rd"] if moves else [])
            label = f"{name:9s} {algo}{' rd' if moves else ''}"
            try:
                out, _ = run_mars(prefix, a.trace, args)
                tr = parse_trace(out)
                problems = diff(tr, expected(t, s, g, algo, moves))
                gs = graph_size(t, s, g, moves)
                sm = tr["summary"]
                if (sm.get("v"), sm.get("e")) != (gs["v"], gs["e"]):
                    problems.append(f"graph size: mips v={sm.get('v')} e={sm.get('e')} python v={gs['v']} e={gs['e']}")
                work = sm.get("pops", 0) + sm.get("scans", 0) + sm.get("sifts", 0)
                bound = work_bound(algo, gs)
                if work > bound:
                    problems.append(f"work {work} exceeds its bound {bound}")
                label += f"  work {work:5d} / bound {bound:6d} ({100 * work / bound:5.1f}%)" if bound else ""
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
    except NotImplementedError:
        print("Quant Guild cross-check skipped: reference/python/algorithms.py still has stubs")
        qg_bad = 0
    except Exception as e:  # noqa: BLE001 - their code, their API; report, don't crash
        print(f"Quant Guild cross-check could not run: {type(e).__name__}: {e}")
        qg_bad = 0
    return 1 if failures or qg_bad else 0


def build_cache_runner(mars: str, caches=None) -> list[str] | None:
    """Compile harness/MarsCache.java against the MARS jar (once) and return the command."""
    src = os.path.join(ROOT, "harness", "MarsCache.java")
    out = os.path.join(ROOT, "harness", "build")
    cls = os.path.join(out, "MarsCache.class")
    if not os.path.exists(mars):
        print(f"--cache needs the MARS jar itself: can't find {mars}", file=sys.stderr)
        return None
    if not os.path.exists(cls) or os.path.getmtime(cls) < os.path.getmtime(src):
        p = subprocess.run(["javac", "-nowarn", "-cp", mars, "-d", out, src], capture_output=True, text=True)
        if p.returncode != 0:
            print(f"javac failed:\n{p.stdout}{p.stderr}", file=sys.stderr)
            return None
    cmd = JAVA + ["-cp", mars + os.pathsep + out, "MarsCache"]
    for b, w, k in (caches or CACHES):
        cmd += ["-c", f"{b},{w},{k}"]
    return cmd


def run_cache(cmd: list[str], asm: str, args: list[str]) -> tuple[str, int, list[tuple[int, int]]]:
    """Run under MarsCache -> (program output, instructions, [(accesses, hits) per cache])."""
    p = subprocess.run(cmd + [asm, "pa"] + args, cwd=ROOT, capture_output=True, text=True, timeout=600)
    if p.returncode != 0 or "Error in" in p.stdout or "GUARD FAILED" in p.stdout:
        raise RuntimeError(f"{' '.join(cmd)} {asm} {args}\n{p.stdout}\n{p.stderr}")
    caches, instr, keep = [], None, []
    for line in p.stdout.split("\n"):
        if line.startswith("cache="):
            kv = dict(x.split("=", 1) for x in line.split())
            caches.append((int(kv["accesses"]), int(kv["hits"])))
        elif line.startswith("instructions="):
            instr = int(line.split("=", 1)[1])
        else:
            keep.append(line)
    return "\n".join(keep), instr, caches


def cache_label(b: int, w: int, k: int) -> str:
    return f"{b * w * 4}B_{'dm' if k == 1 else f'{k}way'}"


def measure(prefix, mazes, algos, cache_cmd=None, build="src/measure.asm") -> int:
    """Instructions (and, with cache_cmd, data cache hit rates) spent searching.

    Every number is (full run) - (base run), so loading the maze and setting up
    are excluded. For the cache, the base run's accesses and hits are
    subtracted too; the search starts with whatever setup left in the cache,
    exactly as it does in the GUI, so the first few accesses can hit or miss
    on setup's leftovers. With 1000+ cells' worth of accesses that is noise.
    """
    os.makedirs(os.path.join(ROOT, "results"), exist_ok=True)
    out_path = os.path.join(ROOT, "results", "instructions.csv" if build == "src/measure.asm"
                            else "instructions_" + os.path.basename(build)[:-4] + ".csv")
    labels = [cache_label(*c) for c in CACHES] if cache_cmd else []
    rows = []
    hdr = f"{'maze':9s} {'algorithm':12s} {'status':7s} {'expanded':>8s} {'peak':>5s} " \
          f"{'steps':>5s} {'cost':>5s} {'instr':>9s} {'instr/exp':>9s}"
    if cache_cmd:
        hdr += f" {'accesses':>9s}" + "".join(f" {lab:>10s}" for lab in labels) + f" {'batched':>9s}"
    print(hdr)
    print("-" * len(hdr))
    for name, (t, s, g) in mazes.items():
        rel = maze_arg(name)
        for algo, moves in cases_for(name, t, algos):
            args = [algo, rel] + (["rd"] if moves else [])
            if cache_cmd:
                out, total, cf = run_cache(cache_cmd, build, args)
                _, base, cb = run_cache(cache_cmd, build, args + ["base"])
            else:
                out, total = run_mars(prefix, build, args)
                _, base = run_mars(prefix, build, args + ["base"])
            sm = parse_trace(out)["summary"]
            instr = total - base
            if cache_cmd:                     # the batched build: same search, one call
                bout, btotal, bcf = run_cache(cache_cmd, "src/measure_batch.asm", args)
                _, bbase, bcb = run_cache(cache_cmd, "src/measure_batch.asm", args + ["base"])
                bsm = parse_trace(bout)["summary"]
                same = all(bsm[k] == sm[k] for k in ("status", "expanded", "peak", "steps", "cost"))
                if not same:
                    raise RuntimeError(f"batched build disagrees on {name} {algo}: {bsm} vs {sm}")
            per = instr / sm["expanded"] if sm["expanded"] else 0
            label = algo + (" rd" if moves else "")
            line = (f"{name:9s} {label:12s} {sm['status']:7s} {sm['expanded']:8d} {sm['peak']:5d} "
                    f"{sm['steps']:5d} {sm['cost']:5d} {instr:9d} {per:9.1f}")
            row = dict(maze=name, algorithm=label, status=sm["status"], expanded=sm["expanded"],
                       peak_frontier=sm["peak"], path_steps=sm["steps"], path_cost=sm["cost"],
                       search_instructions=instr, instructions_per_expansion=round(per, 1))
            if cache_cmd:
                acc = cf[0][0] - cb[0][0]
                row["data_accesses"] = acc
                line += f" {acc:9d}"
                for lab, (fa, fh), (ba, bh) in zip(labels, cf, cb):
                    a_, h_ = fa - ba, fh - bh
                    rate = h_ / a_ if a_ else 0.0
                    row[f"hit_rate_{lab}"] = round(rate, 4)
                    row[f"misses_{lab}"] = a_ - h_
                    line += f" {rate * 100:9.1f}%"
                row["batch_instructions"] = btotal - bbase
                row["batch_data_accesses"] = bcf[0][0] - bcb[0][0]
                for lab, (fa, fh), (ba, bh) in zip(labels, bcf, bcb):
                    row[f"batch_misses_{lab}"] = (fa - fh) - (ba - bh)
                line += f" {btotal - bbase:9d}"
            print(line)
            rows.append(row)
    with open(out_path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"\nwrote {os.path.relpath(out_path, ROOT)}")
    return 0


def sweep(cmd, mazes, build="src/measure.asm") -> int:
    """Hit rate and misses for every SWEEP cache, search only (full run - base run)."""
    os.makedirs(os.path.join(ROOT, "results"), exist_ok=True)
    out_path = os.path.join(ROOT, "results", "cache_sweep.csv")
    rows = []
    for name, (t, s, g) in mazes.items():
        rel = maze_arg(name)
        for algo in SWEEP_ALGOS:
            args = [algo, rel]
            out, _, cf = run_cache(cmd, build, args)
            _, _, cb = run_cache(cmd, build, args + ["base"])
            sm = parse_trace(out)["summary"]
            if sm["status"] != "found":
                continue
            line = f"{name:9s} {algo:9s}"
            for (b, w, k), (fa, fh), (ba, bh) in zip(SWEEP, cf, cb):
                acc, hits = fa - ba, fh - bh
                rows.append(dict(maze=name, algorithm=algo, cache_bytes=b * w * 4, ways=k,
                                 accesses=acc, misses=acc - hits, hit_rate=round(hits / acc, 4)))
                line += f" {100 * hits / acc:5.1f}"
            print(line)
    with open(out_path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"\nwrote {os.path.relpath(out_path, ROOT)}  (columns: " +
          " ".join(f"{b * w * 4}B/{k}w" for b, w, k in SWEEP) + ")")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
