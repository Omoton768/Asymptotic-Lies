"""The optimization ladder: every rung checked for correctness, then profiled.

  python3 harness/ablation.py                 main ladder, every algorithm and maze
  python3 harness/ablation.py --side          plus the side rungs
  python3 harness/ablation.py --mazes weighted --algos dijkstra --rungs r0,r2,r4
  python3 harness/ablation.py --l1 256,4,1 --no-l2 --out results/ablation_4k   (4 KB direct-mapped L1)

Each rung is one build (src/variants.md). For every (maze, algorithm, rung) it:
 1. diffs the rung's trace twin against the Python reference cell for cell, then checks V, E,
    the work bound, and that the path is legal and optimal;
 2. runs the measured build under MarsCache's profiler and checks its summary line too;
 3. records the profiler's numbers for the search alone (first fetch of m_loop to first fetch of m_report).
Any problem is printed and makes the run exit 1; its numbers are still recorded, flagged.
Writes results/ablation.json and .csv (--out changes the prefix).

A rung only runs the algorithms it changes (see RUNGS). The rest have the same code as in the rung before.
"""
from __future__ import annotations

import argparse
import concurrent.futures as cf
import csv
import json
import os
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.join(ROOT, "harness"))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import compare  # noqa: E402
import ref_search as ref  # noqa: E402
from gen_maze import read_bin  # noqa: E402

ALL = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs", "dp"]
SEARCH = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs"]
HEAP = ["dijkstra", "astar", "greedy"]

# (key, label, measured build, trace twin, algorithms it changes)
RUNGS = [
    ("r0", "R0 baseline", "src/measure.asm", "src/trace.asm", ALL),
    ("r1", "R1 one call per search", "src/measure_batch.asm", "src/trace.asm", ALL),
    ("r2", "R2 + padded arrays", "src/measure_pad.asm", "src/trace_pad.asm", ALL),
    ("r3", "R3 + 4-ary heap, rolling DP", "src/measure_h4.asm", "src/trace_h4.asm", HEAP + ["dp"]),
    ("r4", "R4 + Dial's buckets", "src/measure_dial.asm", "src/trace_dial.asm", ["dijkstra", "astar"]),
    ("r5", "R5 + packed cells", "src/measure_pk.asm", "src/trace_pk.asm", SEARCH),
    ("r6", "R6 + Morton order", "src/measure_mo.asm", "src/trace_mo.asm", SEARCH),
]
# One change at a time, off the main ladder.
SIDE = [
    ("s_dprow", "rolling DP alone (vs R0)", "src/measure_dprow.asm", "src/trace_dprow.asm", ["dp"]),
    ("s_dialb", "Dial alone (vs R2)", "src/measure_dialb.asm", "src/trace_dialb.asm", ["dijkstra", "astar"]),
    ("s_pkb", "packed cells, binary heap (vs R2)", "src/measure_pkb.asm", "src/trace_pkb.asm", SEARCH),
    ("s_mob", "Morton, binary heap (vs s_pkb)", "src/measure_mob.asm", "src/trace_mob.asm", SEARCH),
]
JAVA = ["java", "-Djava.awt.headless=true"]


def profiler_cmd(mars: str, l1: str, l2: str | None, flush: bool, prefetch: bool) -> list[str]:
    build = os.path.join(ROOT, "harness", "build")
    srcs = [os.path.join(ROOT, "harness", f) for f in ("ArchProfiler.java", "MarsCache.java")]
    cls = os.path.join(build, "MarsCache.class")
    if not os.path.exists(cls) or any(os.path.getmtime(cls) < os.path.getmtime(s) for s in srcs):
        p = subprocess.run(["javac", "-nowarn", "-cp", mars, "-d", build] + srcs, capture_output=True, text=True)
        if p.returncode:
            sys.exit(f"javac failed:\n{p.stdout}{p.stderr}")
    cmd = JAVA + ["-cp", mars + os.pathsep + build, "MarsCache", "--profile", l1]
    if l2:
        cmd += ["--l2", l2]
    if flush:
        cmd += ["--flush"]
    if prefetch:
        cmd += ["--prefetch"]
    return cmd


def run_profile(cmd: list[str], asm: str, args: list[str], step: str) -> tuple[dict, dict]:
    p = subprocess.run(cmd + ["--step", step, asm, "pa"] + args, cwd=ROOT, capture_output=True,
                       text=True, timeout=900)
    if p.returncode != 0 or "Error in" in p.stdout or "GUARD FAILED" in p.stdout:
        raise RuntimeError(f"{asm} {' '.join(args)}:\n{p.stdout[-2000:]}\n{p.stderr[-2000:]}")
    prof, summary = None, None
    for line in p.stdout.splitlines():
        if line.startswith("profile="):
            prof = json.loads(line[len("profile="):])
        elif line.startswith("algo="):
            summary = {}
            for kv in line.split():
                k, v = kv.split("=", 1)
                summary[k] = int(v) if v.lstrip("-").isdigit() else v
    if prof is None or summary is None:
        raise RuntimeError(f"no profile or summary line from {asm} {' '.join(args)}:\n{p.stdout[-2000:]}")
    return prof, summary


def check_trace(prefix, trace, maze, t, s, g, algo, moves) -> list[str]:
    args = [algo, compare.maze_arg(maze)] + (["rd"] if moves else [])
    out, _ = compare.run_mars(prefix, trace, args)
    tr = compare.parse_trace(out)
    probs = compare.diff(tr, compare.expected(t, s, g, algo, moves))
    sm = tr["summary"]
    gs = compare.graph_size(t, s, g, moves)
    if (sm.get("v"), sm.get("e")) != (gs["v"], gs["e"]):
        probs.append(f"graph size v={sm.get('v')} e={sm.get('e')}, python v={gs['v']} e={gs['e']}")
    work = sm.get("pops", 0) + sm.get("scans", 0) + sm.get("sifts", 0)
    if work > compare.work_bound(algo, gs):
        probs.append(f"work {work} exceeds its bound {compare.work_bound(algo, gs)}")
    probs += ref.verify_path_optimal(t, s, g, algo, moves, sm.get("status"), tr["path"], sm.get("cost"))
    return probs


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--mars", default=os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar")))
    ap.add_argument("--mazes")
    ap.add_argument("--mazedir", default=compare.MAZE_DIR)
    ap.add_argument("--algos")
    ap.add_argument("--rungs", help="comma-separated rung keys (r0..r6, s_*)")
    ap.add_argument("--side", action="store_true", help="include the side rungs")
    ap.add_argument("--l1", default="8,4,1", help="L1 sets,blockWords,ways (default: MARS's 128 B direct-mapped)")
    ap.add_argument("--l2", default="32,4", help="L2 sets,ways (default 2 KB 4-way)")
    ap.add_argument("--no-l2", action="store_true")
    ap.add_argument("--flush", action="store_true", help="cold caches and predictor at the window opening")
    ap.add_argument("--prefetch", action="store_true")
    ap.add_argument("--out", default=os.path.join(ROOT, "results", "ablation"))
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 4) - 2))
    a = ap.parse_args()

    compare.MAZE_DIR = os.path.abspath(a.mazedir)
    names = sorted(n[:-4] for n in os.listdir(compare.MAZE_DIR) if n.endswith(".bin"))
    if a.mazes:
        names = [n for n in names if n in a.mazes.split(",")]
    algos = a.algos.split(",") if a.algos else ALL
    rungs = RUNGS + (SIDE if a.side else [])
    if a.rungs:
        rungs = [r for r in RUNGS + SIDE if r[0] in a.rungs.split(",")]
    mazes = {n: read_bin(os.path.join(compare.MAZE_DIR, n + ".bin")) for n in names}
    prefix = compare.JAVA + ["-jar", a.mars]
    pcmd = profiler_cmd(a.mars, a.l1, None if a.no_l2 else a.l2, a.flush, a.prefetch)

    jobs = []
    for name, (t, s, g) in mazes.items():
        for algo, moves in compare.cases_for(name, t, algos):
            for key, label, measure, trace, applies in rungs:
                if algo in applies:
                    jobs.append((name, algo, moves, key, label, measure, trace))

    def traced(tkey):
        trace, name, algo, moves = tkey
        t, s, g = mazes[name]
        try:
            return tkey, check_trace(prefix, trace, name, t, s, g, algo, moves)
        except Exception as e:  # noqa: BLE001
            return tkey, [f"trace run failed: {e}"]

    def one(job):
        name, algo, moves, key, label, measure, trace = job
        t, s, g = mazes[name]
        probs = list(trace_cache[(trace, name, algo, moves)])
        step = "srch_s_pop"
        if algo == "dp":
            step = "dprow_cell" if key in ("r3", "s_dprow") else "dp_cell"
        args = [algo, compare.maze_arg(name)] + (["rd"] if moves else [])
        try:
            prof, sm = run_profile(pcmd, measure, args, step)
        except Exception as e:  # noqa: BLE001
            return dict(maze=name, algorithm=algo + (" rd" if moves else ""), rung=key, label=label,
                        ok=False, problems=probs + [f"measured run failed: {e}"])
        want = compare.expected(t, s, g, algo, moves).summary()
        for k, v in want.items():
            if sm.get(k) != v:
                probs.append(f"measured build {k}: mips={sm.get(k)} python={v}")
        rec = dict(maze=name, algorithm=algo + (" rd" if moves else ""), rung=key, label=label,
                   ok=not probs, problems=probs, expanded=sm.get("expanded"), path_steps=sm.get("steps"),
                   cost=sm.get("cost"), peak=sm.get("peak"))
        prof = dict(prof)
        prof["step_count"] = prof.pop("steps", 0)           # the profiler's steps, not the path's
        rec.update(prof)
        return rec

    # Trace twins shared by several rungs (R0 and R1 both use trace.asm) run once each.
    tkeys = sorted({(j[6], j[0], j[1], j[2]) for j in jobs})
    print(f"{len(tkeys)} trace checks, then {len(jobs)} profiled runs ({len(rungs)} rungs, {len(mazes)} mazes),"
          f" {a.jobs} at a time ...", flush=True)
    with cf.ThreadPoolExecutor(max_workers=a.jobs) as ex:
        trace_cache = dict(ex.map(traced, tkeys))
        records = list(ex.map(one, jobs))

    records.sort(key=lambda r: (r["maze"], r["algorithm"], [k for k, *_ in RUNGS + SIDE].index(r["rung"])))
    bad = [r for r in records if not r["ok"]]
    for r in bad:
        print(f"FAIL {r['maze']} {r['algorithm']} {r['rung']}: " + "; ".join(r["problems"][:3]))

    os.makedirs(os.path.dirname(a.out), exist_ok=True)
    meta = dict(l1=a.l1, l2=None if a.no_l2 else a.l2, flush=a.flush, prefetch=a.prefetch,
                rungs=[dict(key=k, label=lab, measure=m, trace=tr, algorithms=ap_) for k, lab, m, tr, ap_ in rungs])
    with open(a.out + ".json", "w") as f:
        json.dump(dict(config=meta, runs=records), f, indent=1)
    cols = ["maze", "algorithm", "rung", "label", "ok", "expanded", "path_steps", "cost", "peak", "ic", "mem",
            "reads", "writes", "l1_hits", "l1_misses", "read_misses", "write_misses", "compulsory", "conflict",
            "capacity", "l2_hits", "l2_misses", "prefetches", "util_pct", "evicted_lines", "branches",
            "branch_mispred", "bp_acc", "jalr", "jr", "cycles", "step_count", "p50_step", "p95_step",
            "p99_step", "max_step", "set_misses"]
    with open(a.out + ".csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(cols)
        for r in records:
            row = dict(r)
            row["set_misses"] = " ".join(map(str, r.get("set_misses", [])))
            w.writerow([row.get(c, "") for c in cols])

    # summary: per algorithm, totals over the mazes, per rung
    print(f"\n{'algorithm':12s} {'rung':4s} {'instr':>9s} {'L1 miss':>8s} {'conflict':>8s} {'L2 miss':>8s}"
          f" {'mispred':>8s} {'cycles':>10s} {'p99 step':>9s}")
    for algo in sorted({r["algorithm"] for r in records}, key=lambda x: (ALL.index(x.split()[0]), x)):
        for key in [k for k, *_ in RUNGS + SIDE]:
            rs = [r for r in records if r["algorithm"] == algo and r["rung"] == key and "ic" in r]
            if not rs:
                continue
            tot = {f: sum(r.get(f, 0) for r in rs) for f in ("ic", "l1_misses", "conflict", "l2_misses",
                                                            "branch_mispred", "cycles")}
            p99 = max(r.get("p99_step", 0) for r in rs)
            print(f"{algo:12s} {key:4s} {tot['ic']:9d} {tot['l1_misses']:8d} {tot['conflict']:8d}"
                  f" {tot['l2_misses']:8d} {tot['branch_mispred']:8d} {tot['cycles']:10d} {p99:9d}")
    print(f"\n{len(records) - len(bad)}/{len(records)} runs correct; wrote {os.path.relpath(a.out, ROOT)}.json/.csv")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
