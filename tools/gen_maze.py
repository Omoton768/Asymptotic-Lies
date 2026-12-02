"""Write maze files for MARS into src/mazes/.

Run from the repo root:   python3 tools/gen_maze.py
It regenerates the standard set (same seeds -> same mazes every time). The
generated files are committed so nobody else has to run this.

Every maze follows the contract the MIPS code relies on:
  - 32x32 grid, cell i = r*32 + c (row-major, 1024 cells)
  - terrain[i] = -1 for a wall, otherwise the cost of ENTERING that cell (0..9)
  - the outer ring (row 0, row 31, col 0, col 31) is always wall, so the search
    never needs bounds checks: a neighbor of an open cell is always on the grid
  - start and goal are open interior cells

Two formats per maze:
  name.asm  terrain first, one .word line per grid row (32 values), then
            maze_start and maze_goal. .include it right after imageBuffer.
  name.bin  the same 1026 words as raw little-endian 32-bit ints
            (terrain[0..1023], start, goal). Loaded at runtime by fileio.asm.

The perfect-maze carver is the same randomized depth-first "recursive
backtracker" as the Python reference's Grid.generate_maze, run on a 31x31
room lattice so the border stays solid.
"""

from __future__ import annotations

import os
import random
import struct
import sys

ROWS = COLS = 32
N = ROWS * COLS
WALL = -1

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(HERE, "..", "src", "mazes")


def idx(r: int, c: int) -> int:
    return r * COLS + c


def blank(fill: int) -> list[int]:
    """All interior cells = fill, border = wall."""
    t = [fill] * N
    for i in range(COLS):
        t[idx(0, i)] = t[idx(ROWS - 1, i)] = WALL
        t[idx(i, 0)] = t[idx(i, COLS - 1)] = WALL
    return t


def reachable(t: list[int], start: int, goal: int) -> bool:
    """Plain BFS on open cells (used only to reject unsolvable random maps)."""
    seen = [False] * N
    queue = [start]
    seen[start] = True
    head = 0
    while head < len(queue):
        cur = queue[head]
        head += 1
        if cur == goal:
            return True
        for d in (-COLS, COLS, -1, 1):
            n = cur + d
            if t[n] != WALL and not seen[n]:
                seen[n] = True
                queue.append(n)
    return False


def perfect(seed: int) -> tuple[list[int], int, int]:
    """Recursive backtracker over rooms at odd (r, c) in 1..29: exactly one path
    between any two open cells. Rows/cols 30 and 31 stay wall."""
    rng = random.Random(seed)
    t = [WALL] * N
    t[idx(1, 1)] = 1
    stack = [(1, 1)]
    while stack:
        r, c = stack[-1]
        dirs = [(-2, 0), (2, 0), (0, -2), (0, 2)]
        rng.shuffle(dirs)
        for dr, dc in dirs:
            nr, nc = r + dr, c + dc
            if 1 <= nr <= 29 and 1 <= nc <= 29 and t[idx(nr, nc)] == WALL:
                t[idx(r + dr // 2, c + dc // 2)] = 1
                t[idx(nr, nc)] = 1
                stack.append((nr, nc))
                break
        else:
            stack.pop()
    return t, idx(1, 1), idx(29, 29)


def loops(seed: int, fraction: float = 0.15) -> tuple[list[int], int, int]:
    """A perfect maze with some inner walls knocked out, so there are several
    routes to the goal (BFS/A* and DFS stop agreeing on the path)."""
    t, s, g = perfect(seed)
    rng = random.Random(seed + 1000)
    for r in range(1, 30):
        for c in range(1, 30):
            i = idx(r, c)
            if t[i] != WALL:
                continue
            between_lr = r % 2 == 1 and c % 2 == 0 and t[i - 1] != WALL and t[i + 1] != WALL
            between_ud = r % 2 == 0 and c % 2 == 1 and t[i - COLS] != WALL and t[i + COLS] != WALL
            if (between_lr or between_ud) and rng.random() < fraction:
                t[i] = 1
    return t, s, g


def costed(t: list[int], seed: int, cost_fn) -> list[int]:
    """Give every open cell (except start/goal handled by the caller) a cost."""
    rng = random.Random(seed)
    return [WALL if v == WALL else cost_fn(rng) for v in t]


def right_down_ok(t: list[int], s: int, g: int) -> bool:
    """True if the goal can be reached moving only right or down (DP sweep)."""
    ok = [False] * N
    ok[s] = True
    for r in range(1, ROWS - 1):
        for c in range(1, COLS - 1):
            i = idx(r, c)
            if t[i] != WALL and not ok[i]:
                ok[i] = ok[i - 1] or ok[i - COLS]
    return ok[g]


def staircase_maze(seed: int) -> tuple[list[int], int, int]:
    """A maze with loops plus one carved right/down staircase from start to
    goal, so the DP sweep (right and down moves only) always has a route."""
    t, s, g = loops(seed, 0.30)
    rng = random.Random(seed + 2000)
    r, c = 1, 1
    while (r, c) != (29, 29):
        if r == 29 or (c < 29 and rng.random() < 0.5):
            c += 1
        else:
            r += 1
        if t[idx(r, c)] == WALL:
            t[idx(r, c)] = 1
    assert right_down_ok(t, s, g)
    return t, s, g


def with_costs(builder, seed: int, cost_fn):
    t, s, g = builder()
    t = costed(t, seed, cost_fn)
    t[s] = t[g] = 1
    assert reachable(t, s, g)
    return t, s, g


MAZES = {
    # name: (builder, description). Every layout is a carved maze; they differ
    # in how many shortcut walls are knocked out and in what cells cost.
    "perfect": (lambda: perfect(7), "perfect maze, unit costs (exactly one path)"),
    "loops": (lambda: loops(11), "maze with a few shortcuts, unit costs"),
    "empty": (lambda: loops(17, 0.65), "wide maze: most inner walls knocked out (shown as WIDE)"),
    "open": (lambda: loops(21, 0.45), "maze with many shortcuts, unit costs"),
    "weighted": (lambda: with_costs(lambda: loops(5, 0.30), 55,
                                    lambda rng: rng.randint(2, 9) if rng.random() < 0.4 else 1),
                 "maze with shortcuts, costs 1-9 (Dijkstra vs BFS)"),
    "zero_one": (lambda: with_costs(lambda: loops(13, 0.30), 63, lambda rng: rng.randint(0, 1)),
                 "maze with shortcuts, costs 0 or 1 (0-1 BFS vs Dijkstra)"),
    "dp": (lambda: with_costs(lambda: staircase_maze(3), 33, lambda rng: rng.randint(1, 9)),
           "maze with a right/down route, costs 1-9 (DP sweep vs right/down Dijkstra)"),
}


def check(t: list[int], s: int, g: int) -> None:
    assert len(t) == N
    for i in range(COLS):
        for b in (idx(0, i), idx(ROWS - 1, i), idx(i, 0), idx(i, COLS - 1)):
            assert t[b] == WALL, "border must be wall"
    assert t[s] != WALL and t[g] != WALL
    assert all(v == WALL or 0 <= v <= 9 for v in t)


def write_asm(path: str, name: str, desc: str, t: list[int], s: int, g: int) -> None:
    lines = [
        f"# Maze '{name}': {desc}.",
        "# Generated by tools/gen_maze.py; regenerate instead of editing by hand.",
        "# terrain: one row per line, 32 words each; -1 = wall, else cost of entering.",
        "terrain:",
    ]
    for r in range(ROWS):
        lines.append("\t.word " + ", ".join(str(v) for v in t[r * COLS:(r + 1) * COLS]))
    lines.append(f"maze_start:\t.word {s}\t# (row {s // COLS}, col {s % COLS})")
    lines.append(f"maze_goal:\t.word {g}\t# (row {g // COLS}, col {g % COLS})")
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def write_bin(path: str, t: list[int], s: int, g: int) -> None:
    with open(path, "wb") as f:
        f.write(struct.pack("<1026i", *t, s, g))


def read_bin(path: str) -> tuple[list[int], int, int]:
    """Load a .bin maze (used by the harness)."""
    with open(path, "rb") as f:
        data = f.read()
    if len(data) != 1026 * 4:
        raise ValueError(f"{path}: expected 4104 bytes, got {len(data)}")
    words = list(struct.unpack("<1026i", data))
    return words[:N], words[N], words[N + 1]


DISPLAY = {"empty": "WIDE"}  # on-screen names that differ from the file name


def write_bank(path: str, mazes: list[tuple[str, list[int], int, int]]) -> None:
    """Every maze in one data file for the demo's L key (no file I/O needed).
    Each layout is 1026 words laid out like terrain/maze_start/maze_goal, so
    switching is a plain copy. Labels are prefixed mzb_."""
    lines = [
        "# Maze bank for demo.asm: every standard layout, assembled into the program,",
        "# so the L key can switch layouts wherever MARS was launched from.",
        "# Generated by tools/gen_maze.py; regenerate instead of editing by hand.",
        "# Each layout: 1024 terrain words, then start, then goal (same as a .bin).",
        "\t.align 2",
    ]
    for name, t, s, g in mazes:
        lines.append(f"mzb_{name}:")
        for r in range(ROWS):
            lines.append("\t.word " + ", ".join(str(v) for v in t[r * COLS:(r + 1) * COLS]))
        lines.append(f"\t.word {s}, {g}")
    lines.append(f"mzb_count:\t.word {len(mazes)}")
    lines.append("mzb_table:\t.word " + ", ".join(f"mzb_{n}" for n, *_ in mazes))
    lines.append("mzb_names:\t.word " + ", ".join(f"mzb_n_{n}" for n, *_ in mazes))
    for name, *_ in mazes:
        label = DISPLAY.get(name, name.upper().replace("_", "-"))
        lines.append(f'mzb_n_{name}:\t.asciiz "{label:<8s}"')
    lines.append("\t.align 2")
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def main(argv: list[str]) -> int:
    os.makedirs(OUT_DIR, exist_ok=True)
    bank = []
    for name, (build, desc) in MAZES.items():
        t, s, g = build()
        check(t, s, g)
        write_asm(os.path.join(OUT_DIR, name + ".asm"), name, desc, t, s, g)
        write_bin(os.path.join(OUT_DIR, name + ".bin"), t, s, g)
        bank.append((name, t, s, g))
        walls = sum(v == WALL for v in t)
        print(f"{name:9s} start={s:4d} goal={g:4d} walls={walls:4d}  {desc}")
    write_bank(os.path.join(OUT_DIR, "bank.asm"), bank)
    print("bank.asm  all layouts for the demo's L key")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
