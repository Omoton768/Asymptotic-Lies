# Asymptotic Lies

A maze game written in MIPS assembly for MARS 4.5. BFS, DFS, Dijkstra, A*, Greedy, 0-1 BFS and a
right/down DP sweep solve 32×32 mazes live on the Bitmap Display, all sharing one search loop. In
*Stump the Search* you place walls to make the algorithm work as hard as possible.

![A* on LOOPS: three walls force a long detour, +359](docs/gifs/high_score.gif)

![Dijkstra on WEIGHTED: walls that seal off side rooms cut its work, -261](docs/gifs/negative_score.gif)

![Greedy on PERFECT: one wall on the only route, BLOCKED](docs/gifs/blocked.gif)

Repository: https://github.com/Omoton768/Asymptotic-Lies

## Setup

- Java 11 or newer
- [Mars4_5.jar](https://github.com/dpetersanderson/MARS/releases/download/v.4.5.1/Mars4_5.jar), saved in the repo root
- Python 3.9+ for the tests (standard library only)

## Run

1. From the repo root: `java -jar Mars4_5.jar`. In Settings, turn off *Assemble all files in directory*.
2. Open `src/demo.asm`.
3. Tools > Bitmap Display: unit 1×1, display **512×512**, base **0x10010000**. Set the size first,
   then Connect to MIPS (if you connect first, the bottom half stays black).
4. Tools > Keyboard and Display MMIO Simulator: Connect to MIPS. You type in its lower box.
5. Run speed slider to max, then Assemble and Run.

## Play

The algorithm first solves the maze as it is (the baseline). Then you get 30 walls. A run's **work**
is cells expanded + 2 × path steps, and your **score** is your work minus the baseline's, so every
round starts at 0. If your walls block the goal, the run doesn't count. Runs are logged to
`game_scores.csv`.

| Key | Action |
|---|---|
| `w` `a` `s` `d` | move the cursor (Shift moves 4) |
| `x` | add a wall, or take one of yours back |
| `space` | run or pause |
| `n` / `r` | one step / reset the run |
| `+` / `-` | faster / slower |
| `c` | clear your walls |
| `1`-`7` | BFS, DFS, Dijkstra, A*, Greedy, 0-1 BFS, DP sweep |
| `l` / `m` | next maze / random maze |
| `q` | quit |

## Tests

```
bash scripts/test_all.sh          # every build, every algorithm on the 7 mazes, a quick game run
bash scripts/test_all.sh --full   # adds the worst-case and random stress mazes and the full game suite
```

Every build, the baseline and each cache build, has to match a Python reference cell by cell.
The game tests play `demo.asm` in MARS and check every score, rule and key. GitHub Actions runs
`--full` on every push.

## Measurements

`python3 harness/compare.py --measure --cache` writes instructions, cells expanded and cache misses
to `results/instructions.csv`. What they show is in [results/README.md](results/README.md).

## Docs

- [docs/DESIGN.md](docs/DESIGN.md): how the code is put together (modules, a search step, a round, memory
  layout, testing, the cache builds)
- [results/README.md](results/README.md): what we measured and what it shows
- [src/variants.md](src/variants.md): which build is which optimization

## Credits

Dane Miller and Dylan Didier, COMP 3350, Auburn University, Fall 2026. Search semantics, colors and
controls follow Roman Paolucci's *Grid World Search* (Quant Guild Library).
