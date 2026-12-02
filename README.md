# Asymptotic Lies

Does Big-O actually predict real cost once memory access patterns come into play?

BFS, DFS, Dijkstra's and A* written in MIPS assembly, solving mazes on a 32×32 grid and animated live on the MARS Bitmap Display. All four share one search core. The only thing that changes between them is the frontier, the structure holding cells waiting to be explored: a queue for BFS, a stack for DFS, and a min-heap for Dijkstra's and A*. (Greedy best-first comes along for free on the same heap, as in the reference.)

Every algorithm runs on the same mazes, and we compare instructions executed, cells expanded, peak frontier size and cache hit rate using MARS's Instruction Counter and Data Cache Simulator. Two more head-to-heads where both sides are guaranteed the same answer but touch memory differently:

- 0-1 BFS (a deque instead of a heap) vs Dijkstra's when every move costs 0 or 1
- a dynamic-programming sweep vs Dijkstra's on grids where you can only move right or down

The behavior of each search (neighbor order, when a cell counts as visited, tie-breaking, what "peak frontier" counts) matches the Quant Guild *Grid World Search* reference exactly, and `harness/compare.py` checks it cell by cell.

## Running the demo

1. Get [MARS 4.5](https://github.com/dpetersanderson/MARS/releases) and put `Mars4_5.jar` in the repo root (it's in `.gitignore`).
2. Launch it from the repo root (`java -jar Mars4_5.jar`). The demo runs from anywhere; `game_scores.csv` is written in the folder MARS starts in.
3. In Settings, make sure **Assemble all files in directory** is off. Otherwise every `.asm` in `src/` gets assembled together and the labels collide.
4. Open `src/demo.asm`.
5. Tools → Bitmap Display. Set **Display Height in Pixels to 512** (the default is 256). Keep the other defaults: unit width and height 1, display width 512, base address 0x10010000 (static data). Then Connect to MIPS. **Set the height before you connect:** the Bitmap Display picks which memory to watch when you connect, so if you change the height afterwards it still draws only the top 256 rows (the bottom stays black). If that happens, click Disconnect from MIPS, then Connect to MIPS, then Assemble and Run again. MARS resets the height to 256 every time it starts.
6. Tools → Keyboard and Display MMIO Simulator → Connect to MIPS. Only its lower (keyboard) box is used: click it, then type.
7. Set the Run speed slider to max, then Assemble and Run. (Below max, MARS runs about 30 instructions a second, and drawing the starting maze alone would take hours.)

Open only the entry file (`demo.asm`, `measure.asm` or `trace.asm`). Its `.include` lines pull in the rest; assembling a module like `search.asm` on its own fails with undefined labels. The demo redraws only what changed (every pixel store makes the Bitmap Display repaint), so if you press Reset on the Bitmap Display mid-run, Assemble and Run again to repaint everything.

**The game: stump the search.** The demo opens straight into a round, with A* on the LOOPS maze. Each round goes like this:

1. **Baseline.** The algorithm solves the maze as it is. This run plays at top speed (other keys are ignored for that second), then it's pinned to the mini map in the bottom-right corner and scored.
2. **Your walls.** You get 30. Move the pink cursor with `w a s d` and press `x` to add a wall, or `x` on one of your red walls to take it back. Original walls, the start and the goal can't be touched.
3. **Run.** Press `space` to run the search on your maze. Your score is the number of cells it had to expand plus 2 points for every step of the path it found: **score = EXPANDED + 2 × STEPS**, both shown on the panel. The baseline is scored the same way, so you can see how much worse you made things.

The best walls do two things: they make the search waste effort, and they force a long detour. Detours are where the points are against BFS and Dijkstra, which explore nearly everything anyway; Greedy (`5`) and A* (`4`) are fast only on friendly mazes, and a few well-placed walls can triple their work. The goal must stay reachable: a run that finds no path scores nothing (BLOCKED). If the algorithm can't solve the maze at all (the DP sweep only moves right or down, so it needs the DP layout), the panel says NO PATH and you pick another algorithm or maze.

Your high score is the best of every round since the program started. Each new best for a round is also logged to `game_scores.csv` (algorithm, walls used, cells expanded, path steps, score, baseline). To change the points per step, edit `GAME_STEP_PTS` in `consts.asm`.

| Key | Action |
|-----|--------|
| `w` `a` `s` `d` | move the cursor; with Shift (`W` `A` `S` `D`) it jumps 4 cells |
| `x` | add a wall here, or take one of yours back |
| `space` | run / pause; a finished run scores |
| `n` / `r` | one step / reset the run (your walls stay) |
| `+` / `-` | faster / slower (1 to 64 steps per frame) |
| `c` | clear your walls: a new round on the same maze |
| `1`–`7` | new round with BFS, DFS, Dijkstra, A*, Greedy, 0-1 BFS or the DP sweep |
| `l` | new round on the next layout |
| `m` | new round on a random maze |
| `q` | quit |

Letters work in either case (Shift only matters for the jump). Keys are handled the moment they arrive, even while the maze is being redrawn, so fast typing doesn't drop moves. MARS gives programs no mouse input (the Bitmap Display only shows pixels), so walls are placed with the keyboard cursor.

**The screen.** The maze fills the top-left 416×416 (each cell is 12×12 pixels). The panel around it is drawn in pixel text by `stats.asm`:

- **Right column, top:** algorithm, maze, the round (BASELINE while that run plays, PLAYING after, NO PATH if the algorithm can't solve this maze) and the search status (FOUND is green, NO PATH red).
- **Right column, game:** your last score, the baseline score, walls left and your high score.
- **Right column, search:** cells expanded, frontier size, peak frontier, path steps and cost, speed.
- **Right column, color key:** what each cell color means.
- **Bottom strip:** the controls and the scoring rule.
- **Bottom-right corner:** the round's baseline run as a mini map, with its algorithm, cells expanded and steps just above it.

The MMIO window is only for typing; nothing is printed there (MARS's MMIO text box can stall or hang MARS when a program prints a lot).

**Layouts.** Every layout is a real maze, carved by the same randomized depth-first backtracker as the reference's `generate_maze`. They differ in how many shortcut walls are knocked out (more shortcuts mean more possible routes, so the algorithms disagree more) and in what cells cost. All start top-left at (1,1) and end bottom-right at (29,29). `tools/gen_maze.py` rebuilds them; it uses fixed seeds, so you always get the same mazes.

| On screen | File | What it is | Good for |
|-----------|------|------------|----------|
| PERFECT | `perfect` | a perfect maze: exactly one route between any two cells | DFS vs BFS when there's no choice of path |
| LOOPS | `loops` | the maze with about 15% of the inner walls knocked out | the default; BFS and A* agree, DFS wanders |
| WIDE | `empty` | about 65% knocked out: wide halls with a few walls left | BFS rings and the A* cone; Greedy's dead ends |
| OPEN | `open` | about 45% knocked out | many equally short routes |
| WEIGHTED | `weighted` | a maze with shortcuts; 40% of cells cost 2–9 (brown) | Dijkstra/A* vs BFS: cheapest path ≠ shortest path |
| ZERO-ONE | `zero_one` | a maze with shortcuts; every cell costs 0 (pale blue) or 1 | 0-1 BFS vs Dijkstra |
| DP | `dp` | a maze with one guaranteed right/down staircase; costs 1–9 | DP sweep (`7`) vs right/down Dijkstra (`3` then `t`) |

Pale blue cells are free (cost 0) and brown ones are costly; the darker the brown, the more the cell costs. `m` starts a round on a fresh random perfect maze instead.

## Measuring

**Instruction counts (headless).** From the repo root:

```
python3 harness/compare.py --measure
```

This runs every algorithm on every maze and writes `results/instructions.csv`. For each case it runs `src/measure.asm` twice, once normally and once with `base` (set up, then stop), and reports the difference: the instructions spent searching, excluding loading and setup. By hand:

```
java -jar Mars4_5.jar nc ic src/measure.asm pa dijkstra src/mazes/weighted.bin
java -jar Mars4_5.jar nc ic src/measure.asm pa dijkstra src/mazes/weighted.bin base
```

Arguments: `<algorithm> [maze.bin] [rd] [base]`. Algorithms are `bfs dfs dijkstra astar greedy 01bfs dp`; `rd` restricts moves to right/down (for the DP comparison).

**Cache hit rate (GUI only; MARS has no headless cache simulator).**

1. Open `src/measure.asm`. In Settings, turn on *Program arguments provided to MIPS program*, then type the arguments (e.g. `astar src/mazes/weighted.bin`) in the box above the Text Segment.
2. Tools → Data Cache Simulator: choose a configuration and Connect. Use the same configuration for every algorithm and record it. The default is direct-mapped, 8 blocks × 4 words (128 bytes); try a larger one too, e.g. 4-way set associative, 64 blocks × 4 words (1 KB).
3. Assemble, Reset the cache tool, Run. Record the hit rate and the access count.

The GUI numbers include setup, so also run with `base` added and subtract the access counts. The cache simulator counts every load and store from 0x10000000 up through the stack, so it includes `search_step` saving and restoring `$ra` and `$s0`–`$s7`: 18 stack accesses per call, the same for every search algorithm (the DP step saves 2 registers, so 4). Those nearly always hit, so they pull every hit rate up a little; say so when you compare.

## Checking correctness

```
python3 harness/compare.py      # MIPS (src/trace.asm) vs the Python reference, all algorithms x all mazes
python3 harness/ref_search.py   # the one-loop Python reference vs a transcription of the Quant Guild code
```

`compare.py` diffs the full expansion order, the path, cells expanded, peak frontier, path steps and cost. If the Quant Guild code is in `reference/python/` (`grid.py`, `algorithms.py`), it also checks our reference against it. `src/tests/t_corners.asm` is the `draw_cell` smoke test.

To regenerate the mazes, run `python3 tools/gen_maze.py`. The seeds are fixed, so the output is identical.

## How it fits together

**The contract.** Cell `i = r*32 + c`. `terrain[i]` is `-1` for a wall, otherwise the cost of *entering* the cell (0–9). The outer ring is always wall (`search_init` enforces it), so a neighbor of an open cell is always on the grid and the search does no bounds checks. Neighbor order is up, down, left, right. A cell is goal-tested when it is expanded, not when it is pushed.

**One loop, five knobs.** `search_step` pops a cell, skips it if it was already expanded (a stale duplicate), expands it, and for each neighbor computes `new g = g(cur) + step cost`. If that beats the neighbor's g it records the new g and parent and pushes the neighbor. Each algorithm is a row of `algo_table` in `search.asm`:

| | frontier | step cost | priority | re-push seen cells |
|---|---|---|---|---|
| BFS | queue | 1 | – | no |
| DFS | stack | 0 | – | yes |
| Dijkstra | heap | terrain | g | no |
| A* | heap | terrain | g + Manhattan | no |
| Greedy | heap | terrain | Manhattan | no |
| 0-1 BFS | deque (0-cost to front) | terrain | – | no |

These knobs reproduce the reference exactly. With step cost 1 and a FIFO queue, a cell is never improved after it is first seen, which is BFS's "mark visited when pushed". With step cost 0, a cell's parent is set only the first time it is seen, and re-pushing makes the newest sighting pop first. That is the reference DFS's "mark visited when popped" (with duplicates on the stack). Heap keys are `(priority << 12) | push number`, so ties come out first-in-first-out, the same order as Python's `heapq` on `(priority, counter, cell)`. The frontier is reached through `jalr`, so every algorithm pays the same dispatch cost.

**Builds.** `demo.asm` (animated), `measure.asm` (counts only) and `trace.asm` (prints every expansion for the harness) share all the code. They differ only in the macro file they include: `DRAW_STATE`, `TRACE_EXPAND`, `TRACE_PATH` and `SLEEP` have real bodies in one build and empty bodies (zero instructions) in the others. (The demo's frame loop doesn't use `SLEEP`, though. See "Keyboard input" below.) Every build puts `imageBuffer` first and includes the same maze and `data.asm` next, so the arrays sit at the same addresses everywhere. The queue, stack, heap and deque all share one buffer, `fr_buf`, so each algorithm's frontier also lives at the same address.

**Keyboard input.** MARS 4.5's keyboard tool can deadlock when keys come in quickly. Typing a key makes the tool lock itself and then wait for MARS's memory lock. Reading the receiver data register (`0xffff0004`) makes the simulator hold the memory lock and then wait for the tool's lock. Syscall 32 (sleep) holds the memory lock for the whole sleep. So a key typed during a sleep, while an earlier key was still unread, froze MARS for good. The demo avoids this in two ways. First, it waits out each frame with a clock loop (`demo_wait`, syscall 30) instead of syscall 32. Second, it moves each key out of the receiver into a small queue (`in_pump`, `in_kq`) as soon as the key arrives, and then handles every queued key before the next search step.

**Mazes** (`src/mazes/`, each as an `.asm` include and a `.bin` for runtime loading) are described under **Layouts** above. On `perfect`, `loops`, `empty` and `open`, walls block every right/down-only route, so the DP sweep and right/down Dijkstra correctly report no path there; use `dp` for that comparison.

## Layout

```
src/
  demo.asm            animated, interactive build
  measure.asm         measurement build (counts only)
  trace.asm           correctness build (prints expansions; used by the harness)
  measure_main.asm    body shared by measure.asm and trace.asm
  consts.asm          .eqv constants
  build_demo.asm, build_measure.asm, build_trace.asm   macros per build
  data.asm            every array and variable the search touches
  search.asm          algorithm table, search_init / search_step, path
  queue.asm stack.asm heap.asm deque.asm   frontiers
  dp.asm              right/down DP sweep
  render.asm          draw_cell and friends
  input.asm stats.asm mazegen.asm          demo-only keyboard, side panel (pixel text), random mazes
  game.asm            demo-only stump-the-search rules and scores
  fileio.asm          load .bin mazes (measure build), game_scores.csv
  mazes/              generated mazes (bank.asm: all of them, built into the demo)
  tests/t_corners.asm draw_cell smoke test
harness/  compare.py (diff MARS against the reference, --measure), ref_search.py (Python reference)
tools/    gen_maze.py
```

## Credits

Dane Miller and Dylan Didier, COMP 3350 (Computer Organization and Assembly), Auburn University, Fall 2026.

Search semantics, color palette and controls follow Roman Paolucci's *Grid World Search* (Quant Guild Library, 2026 video lectures, project 130).
