# Optimization variants: one build per rung

The demo (`demo.asm`) never changes: it always uses the baseline layout and frontiers
(`build_demo.asm` fixes them). Every optimization lives in its own **measured build** and its own
**trace twin**, built from the same source files:

```
entry file = consts.asm + build_<mode>.asm + variant_<v>.asm [+ layout_<l>.asm] + measure_main.asm + modules_<m>.asm
```

- `build_measure.asm` / `build_batch.asm` / `build_trace.asm`: macro bodies. The measured builds
  leave the trace hooks, operation counters and guards empty (zero instructions); the trace build
  fills them in. `build_batch.asm` also makes a step loop inside one call (`STEP_LOOP`).
- `variant_*.asm`: `.eqv` choices only: `DATA_PAD` (padding between the per-cell arrays),
  `FR_DIJ_*` (frontier for Dijkstra and A*), `FR_GRD_*` (frontier for Greedy), `DP_INIT`/`DP_STEP`.
  `search.asm`'s algorithm table names these, so a build swaps a frontier without touching the table.
  MARS can't redefine an `.eqv`, so each build picks exactly one variant.
- `layout_*.asm` (packed builds only): how a cell index maps to memory (row-major or Morton) and how
  to step to a neighbor.
- `modules_soa.asm` (separate arrays: `gscore`, `parent`, `closed`) or `modules_packed.asm` (one
  packed word per cell, `search_packed.asm`).

Algorithm names stay the same in every build, so `harness/compare.py --trace src/trace_<v>.asm`
diffs any rung against the Python reference cell for cell, and `harness/ablation.py` checks and
profiles all of them.

## The ladder

| rung | measured build | trace twin | what changes | algorithms it changes |
|---|---|---|---|---|
| R0 | `measure.asm` | `trace.asm` | baseline | all |
| R1 | `measure_batch.asm` | `trace.asm` | one call runs the whole search (no per-step save/restore of 9 registers) | all |
| R2 | `measure_pad.asm` | `trace_pad.asm` | + one 16-byte cache line of padding between the 4 KB per-cell arrays | all |
| R3 | `measure_h4.asm` | `trace_h4.asm` | + cache-line-aligned 4-ary heap (Dijkstra, A*, Greedy), rolling-row DP | Dijkstra, A*, Greedy, DP |
| R4 | `measure_dial.asm` | `trace_dial.asm` | + Dial's bucket queue for Dijkstra and A* | Dijkstra, A* |
| R5 | `measure_pk.asm` | `trace_pk.asm` | + one packed 32-bit word per cell, neighbors unrolled | the six searches |
| R6 | `measure_mo.asm` | `trace_mo.asm` | + Morton (Z-order) layout of the packed cells | the six searches |

Side rungs, one change each: `measure_dprow.asm` (rolling DP alone, vs R0), `measure_dialb.asm`
(Dial alone, vs R2), `measure_pkb.asm` (packed cells with the binary heap, vs R2),
`measure_mob.asm` (Morton with the binary heap, vs `measure_pkb.asm`).

## Every rung is exact

Each rung must expand exactly the same cells in exactly the same order as the baseline, and find
the same path. That holds by construction, and the harness checks it on every maze:

- **Padding, packing, Morton, batching** change where data lives or how often a routine is called,
  never which cell is chosen next.
- **4-ary heap**: keys are `(priority, push number)`, unique, so any correct min-heap pops them in
  the same order as the binary heap.
- **Dial's buckets**: costs are 0..9 and A*'s heuristic is consistent, so every queued priority is
  within 10 of the last one popped. 16 circular buckets therefore hold one priority each, and FIFO
  buckets pop `(priority, push number)` order: the binary heap's order. (Popping a bucket LIFO, as
  the original spec had it, would still be optimal but would change the order.) Greedy's priorities
  aren't monotone, so Greedy never uses Dial.
- **Rolling-row DP**: the same recurrence and tie rule, with one row of costs instead of the table
  and one direction byte per cell for the path.

Beyond the exact diff, `ref_search.verify_path_optimal` checks every reported path is a legal walk
with the reported cost and is optimal for the optimal algorithms, which holds for any frontier order.

## Limits, checked

The trace build runs guards (`GUARD_LT`), so a run that would break a limit stops with
`GUARD FAILED` instead of returning a wrong answer. `ref_search.push_stats` measures the headroom
on every maze:

| limit | where | allowed | worst seen (fixed, worst-case and random mazes) |
|---|---|---|---|
| heap entry priority | 4-ary heap, 10-bit field | < 1024 | 276 |
| pushes per search | 4-ary heap, 12-bit push number | < 4096 | 898 (E + 1 <= 3,481 on any 32x32 grid) |
| priority above the last pop | Dial, 16 buckets | 0..15 | 10 |
| entries of one priority at once | Dial, 1,024 per bucket | < 1024 | 94 |
| g of a cell | packed cell, 16 bits | < 65,535 | 283 (no g can exceed 9 x 900 = 8,100) |

## Changes from the original spec, and why

- **4-ary heap key split: 10-bit priority, 12-bit push number** (the spec had 11/11). An open
  32x32 grid can need up to E + 1 = 3,481 pushes, which an 11-bit counter can't hold. The highest
  priority seen on any maze is 276 (table above), so 10 bits (up to 1,023) leaves plenty of room. Both fit every maze in the repo; this
  split is the one whose push counter can't overflow on any grid.
- **Dial's buckets are FIFO**, not LIFO, so the order matches the heap exactly (see above).
- **The rolling-row DP keeps the path**: the spec's version returned only the cost for a fixed
  (1,1)-(29,29) rectangle. This one handles any start and goal, keeps one direction byte per cell,
  and reproduces `dp.asm`'s cells, path and counters.
- **No separate visited bitset**: in the packed layout the closed flag is a bit of the same word as
  g and the terrain, so one load already answers "wall? closed? cheaper?". A bitset would add a
  second load per neighbor.
- **The unrolled neighbor code keeps the generic frontier call** (`jalr` through the algorithm
  table) instead of a separate copy per frontier: rung R1 already measures what the call overhead
  costs, and one core serves all six searches.
- **The profiler counts a window, not full minus base**: percentiles, line utilization and the 3C
  split can't be subtracted, so `harness/ArchProfiler.java` counts only from the first fetch of
  `m_loop` to the first fetch of `m_report`, the measured search. Its instruction count comes out
  exactly 58 above full minus base on every run, because the base run's report takes 58 more
  instructions than the full run's. `--window all` matches MARS's own count exactly.
- **The profiler watches the whole data segment**, not 0x10010000-0x10040000: the 1 MB frame buffer
  comes first, so every array lives above 0x10110000.
