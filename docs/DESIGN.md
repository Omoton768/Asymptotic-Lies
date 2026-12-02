# How it's built

The map of the code: what each file does, how a search step and a round of the game run, where the
data lives, how we test it, and the cache builds we measured. The numbers are in
[results/README.md](../results/README.md).

## The files

**The game** (only `demo.asm` includes these)

| file | what it does |
|---|---|
| `demo.asm` | entry point. Frame loop: read keys, run search steps, redraw the panel, wait `FRAME_MS` |
| `game.asm` | the rules and the score for *Stump the Search* |
| `input.asm` | keyboard: the MMIO key queue, key bindings, the grid cursor |
| `render.asm` | draws the grid, cursor and mini map from the state arrays (it never reads pixels back) |
| `stats.asm` | the side panel, drawn as text on the Bitmap Display |
| `mazegen.asm` | random mazes for the `m` key |
| `fileio.asm` | loads and saves maze `.bin` files and writes the CSV logs (syscalls 13-16) |

**The search** (every build)

| file | what it does |
|---|---|
| `search.asm` | one search loop for BFS, DFS, Dijkstra, A*, Greedy and 0-1 BFS, plus the path |
| `queue.asm` / `stack.asm` | BFS and DFS frontiers |
| `heap.asm` | binary min-heap, the frontier for Dijkstra, A* and Greedy |
| `deque.asm` | 0-1 BFS frontier (0-cost moves go in front) |
| `dp.asm` | the right/down DP sweep, no frontier at all |
| `consts.asm`, `data.asm` | constants (`.eqv` only) and every array the search uses |
| `mazes/` | the built-in mazes (`.asm`), the same mazes as `.bin` files, and `stumped/` (worst cases) |

**Measurement builds** (no drawing, no input): `measure.asm` counts one search, `trace.asm` prints
every expanded cell for the tests, and `measure_*.asm` / `trace_*.asm` are the cache builds further
down. They share `measure_main.asm`, and the `build_*.asm`, `variant_*.asm`, `layout_*.asm` and
`modules_*.asm` files pick what goes in each one ([src/variants.md](../src/variants.md) has the map).

**Harness** (Python and Java, outside MARS)

| file | what it does |
|---|---|
| `harness/ref_search.py` | the same searches in Python, used as the answer key |
| `harness/compare.py` | runs a trace build in MARS and diffs it against the answer key; also writes the measurements |
| `harness/test_game.py` + `DemoDriver.java` | plays `demo.asm` in MARS by typing keys and checks scores, rules and keys |
| `harness/MarsCache.java` + `ArchProfiler.java` | MARS's cache model run headless, plus the profiler (L2, branch predictor, per-step latency) |
| `harness/ablation.py`, `quant_plots.py` | checks and profiles every cache build, then draws the charts |
| `harness/stump.py`, `cache_regions.py`, `stress_mazes.py`, `plots.py` | worst-case walls, misses per array, random test mazes, the older charts |
| `tools/gen_maze.py`, `tools/record_gifs.py` | writes the maze files; records the README GIFs |
| `scripts/test_all.sh`, `scripts/make_zip.sh` | runs every test; builds the Canvas zip |

## One search loop, seven algorithms

The algorithms only differ in which cell comes off the frontier next. So there's one loop in
`search.asm`, and a row of `algo_table` gives each algorithm its frontier (push and pop routines)
and three numbers:

- step cost = `(terrain & cmask) + cadd`. BFS counts 1 per move (fewest moves), DFS ignores cost,
  and the rest use the cell's weight.
- priority = `(g & gmask) + h`. Greedy masks g out, so only the distance to the goal counts.
- h is the Manhattan distance to the goal for Greedy and A*. With 0-cost cells Manhattan can
  overestimate, so on those mazes A* drops h and runs as Dijkstra.

We did it this way instead of a separate loop per algorithm so they all run the exact same code,
which makes the instruction counts a fair comparison (only the frontier differs).

`search_step` does one expansion:

1. Pop a cell. Empty frontier means no path.
2. Already closed? Then it's a stale copy, skip it. We push a cell again when its cost improves
   instead of updating it in place, because a plain heap has no way to find an entry.
3. Close it and count it. If it's the goal, follow the `parent` links back to get the path. The
   goal test happens here and not at push time, since that's what makes Dijkstra and A* optimal.
4. Look at the 4 neighbors (up, down, left, right). Skip walls and closed cells. If `g + step cost`
   beats the neighbor's `gscore`, store the new cost and parent and push it. (DFS pushes every open
   neighbor, even ones it has seen before.)

The maze's outer ring is always wall, so the neighbor loop never needs a bounds check. The demo
calls `search_step` once per frame so you can watch; the measure builds call it in a loop.

`dp.asm` plugs into the same table but has no frontier: with right/down moves only, a cell's cost is
its weight plus the cheaper of the cell above and the cell to the left, so one row-by-row pass over
the start-goal rectangle solves it.

## A round of the game

1. Pick an algorithm (`1`-`7`) and a maze (`l` or `m`).
2. The baseline: the algorithm solves the maze as it is. Its **work** is cells expanded + 2 × path
   steps. That run gets pinned to the mini map.
3. You place up to 30 walls with `x` (and can take yours back), then run.
4. Score = your run's work minus the baseline's, so every round starts at 0. If your walls block
   the goal, the run doesn't count. Every run goes to `game_scores.csv`.
5. Ending the round puts the maze back the way it was.

The frame loop waits by polling keys instead of syscall 32 (sleep), because MARS holds its memory
lock while sleeping and that can deadlock the keyboard tool.

## Where the data lives

Everything is in `.data`, starting at `0x10010000`:

| label | size | what |
|---|---|---|
| `imageBuffer` | 1 MB | the Bitmap Display (512 × 512 pixels × 4 bytes). It has to be first, since the display reads from the base address |
| `terrain` | 4 KB | one word per cell: -1 for a wall, else the cost (0-9) of stepping in |
| `gscore` | 4 KB | best cost found so far; `INF` = 0x3FFFFFFF (so INF + 9 can't overflow) |
| `parent` | 4 KB | the cell we came from, -1 for none |
| `closed` | 1 KB | one byte per cell: 0 open, 1 expanded, 2 on the final path |
| `fr_buf` | 32 KB | shared by every frontier, since only one search runs at a time |
| scalars | | frontier heads and sizes, the current algorithm's settings, the counters |

Cell `i` is `row * 32 + col`, so the neighbors are `i - 32`, `i + 32`, `i - 1` and `i + 1`. The
measure builds keep `imageBuffer` even though they draw nothing, so every array sits at the same
address as in the demo and the measurements describe the layout the game actually uses.

Separate arrays keep the indexing simple, but they cost us in the cache: `gscore[i]` and `parent[i]`
are exactly 4 KB apart, so in a direct-mapped cache of 4 KB or less they land in the same set and
keep kicking each other out. That's what the padded and packed builds below go after.

## How it's tested

- **Against an answer key.** `trace.asm` prints every expanded cell and the path. `compare.py` runs
  it in MARS and diffs it cell by cell against `ref_search.py`: the order, the path, its cost, cells
  expanded and the peak frontier. It also checks the work stays under the exact bound (V + E for
  BFS, and so on) on every maze.
- **Every cache build too.** Each one has a trace twin that has to match the baseline exactly, same
  cells in the same order. Trace builds also have guards that stop with `GUARD FAILED` if a packed
  field would overflow, instead of giving a wrong answer.
- **Lots of mazes.** The 7 fixed mazes (54 cases), the 29 worst cases `stump.py` found, and random
  stress mazes.
- **The game itself.** `test_game.py` plays `demo.asm` in MARS and checks every score, rule and key.
- **One command.** `bash scripts/test_all.sh` runs all of it (`--full` adds the worst-case and
  stress mazes). GitHub Actions runs `--full` on every push, and there's a pre-push hook
  (`git config core.hooksPath .githooks` turns it on).

## The cache builds (measurement only, the game doesn't change)

Each idea is its own build, stacked into a ladder (R0 to R6) plus a few side builds that change one
thing at a time. That way the demo stays the same, and we can see what each change does by itself.
`harness/ablation.py` checks every build against the answer key and then profiles it.

- **R1, batched.** One call runs the whole search. The baseline calls `search_step` once per step and
  saves and restores 9 registers each time, which is pure overhead.
- **R2, padded arrays.** One 16-byte cache line of padding between `gscore`, `parent` and `closed`,
  so `gscore[i]` and `parent[i]` stop landing in the same cache set.
- **R3, 4-ary heap.** Each entry is one word: priority (10 bits), push number (12 bits), cell (10
  bits), so comparing two entries is one `sltu`. The four children of an entry share one 16-byte
  line, so each level of a sift reads one line, and the tree is half as deep as a binary heap.
  Picking the smallest child uses `sltu` + `movn` instead of branches. R3 also swaps in the
  rolling-row DP (`dp_rolling.asm`): one 32-word row of costs instead of the 4 KB `gscore` table,
  plus a direction byte per cell to rebuild the path.
- **R4, Dial's buckets** (Dijkstra and A*). Step costs are 0-9 and A*'s heuristic is consistent, so
  every priority in the frontier is within 10 of the last one popped. 16 circular buckets cover
  that, so push and pop are O(1). The buckets are first-in-first-out so they pop in exactly the
  heap's order. Greedy's priorities jump around, so Greedy keeps the heap.
- **R5, packed cells.** One word per cell: g in bits 31-16 (0xFFFF = not reached), closed in bit 15,
  the parent's direction in bits 9-8 and the terrain in bits 3-0 (15 = wall). One load answers
  "wall? closed? cheaper?" for a neighbor, where the baseline needs three arrays.
- **R6, Morton order.** Stores the packed cells in Z-order (row and column bits interleaved) so
  cells close in 2D are close in memory.
- **The profiler.** `ArchProfiler.java` (run through `MarsCache --profile`) adds what MARS doesn't
  model: an L2, compulsory/capacity/conflict misses, misses per cache set, how much of each line
  gets used, a branch predictor, and how long each search step takes. It estimates cycles as
  instructions + 12 × L1 misses + 100 × L2 misses + 15 × mispredicted branches. MARS has no
  timing at all, so that's an illustration, not a measurement.

Every build expands the same cells in the same order as the baseline and finds the same path, on
every maze. What changed and by how much is in [results/README.md](../results/README.md), section 7.
