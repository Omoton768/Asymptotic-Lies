"""Write random stress mazes for the correctness checks.

  python3 harness/stress_mazes.py DIR [COUNT] [SEED]

Open grids with random walls and weights (lots of ties, long frontiers, many pushes) and a
random start and goal. Every maze is solvable, and the same seed gives the same mazes.
"""
import os
import random
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from gen_maze import reachable, write_bin  # noqa: E402


def main():
    out = sys.argv[1]
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 12
    rng = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 1)
    os.makedirs(out, exist_ok=True)
    made = 0
    while made < count:
        density = rng.choice([0.0, 0.1, 0.25, 0.35])
        weighted = rng.random() < 0.5
        t = [-1] * 1024
        for r in range(1, 31):
            for c in range(1, 31):
                if rng.random() >= density:
                    t[r * 32 + c] = rng.choice([1] * 6 + list(range(0, 10))) if weighted else 1
        s = rng.randrange(1, 31) * 32 + rng.randrange(1, 31)
        g = rng.randrange(1, 31) * 32 + rng.randrange(1, 31)
        if s == g:
            continue
        t[s] = max(t[s], 1)
        t[g] = max(t[g], 1)
        if not reachable(t, s, g):
            continue
        write_bin(os.path.join(out, f"stress{made:02d}.bin"), t, s, g)
        made += 1
    print(f"wrote {count} mazes to {out}")


if __name__ == "__main__":
    main()
