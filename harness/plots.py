"""Charts for the report, from results/instructions.csv and results/cache_sweep.csv.

  python3 harness/plots.py      (needs matplotlib; run compare.py --measure --cache and --sweep first)

Writes:
  results/instructions_vs_expanded.png  one point per maze (4-way runs that found a path); the
                                        line through each algorithm's points has slope = its
                                        instructions per expanded cell (the frontier's constant)
  results/cache_sweep.png               hit rate vs cache size, direct mapped and 4-way, averaged
                                        over the mazes each algorithm solves
"""
import csv
import os
from collections import defaultdict

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
RES = os.path.join(ROOT, "results")

# fixed categorical order (one hue per algorithm, never reassigned)
ALGOS = [("bfs", "BFS"), ("dfs", "DFS"), ("dijkstra", "Dijkstra"), ("astar", "A*"),
         ("greedy", "Greedy"), ("01bfs", "0-1 BFS"), ("dp", "DP sweep")]
COLORS = ["#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300", "#6250d6"]
MARKERS = ["o", "s", "^", "D", "v", "P", "X"]
INK, INK2, GRID = "#1f1f1e", "#5f5e5a", "#e4e3df"


def style(ax):
    ax.spines[["top", "right"]].set_visible(False)
    ax.spines[["left", "bottom"]].set_color(GRID)
    ax.tick_params(colors=INK2, labelsize=9)
    ax.grid(True, color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)


def instructions_vs_expanded():
    rows = list(csv.DictReader(open(os.path.join(RES, "instructions.csv"))))
    fig, ax = plt.subplots(figsize=(8, 5.2), dpi=200)
    style(ax)
    for (key, name), color, mk in zip(ALGOS, COLORS, MARKERS):
        pts = [(int(r["expanded"]), int(r["search_instructions"])) for r in rows
               if r["algorithm"] == key and r["status"] == "found"]
        if not pts:
            continue
        xs, ys = zip(*pts)
        slope = sum(x * y for x, y in pts) / sum(x * x for x in xs)   # least squares through 0
        ax.scatter(xs, ys, s=36, color=color, marker=mk, edgecolor="white", linewidth=1.2,
                   zorder=3, label=f"{name}: {slope:.0f} instr / cell")
        xmax = max(xs)
        ax.plot([0, xmax], [0, slope * xmax], color=color, linewidth=1.5, alpha=0.6, zorder=2)
    ax.set_xlabel("cells expanded", color=INK2)
    ax.set_ylabel("instructions (search only)", color=INK2)
    ax.set_title("Instructions vs cells expanded: slope = cost per cell, position = how much it prunes",
                 loc="left", fontsize=11, color=INK)
    ax.set_xlim(0, None)
    ax.set_ylim(0, None)
    ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v / 1000:.0f}k"))
    ax.legend(frameon=False, fontsize=8.5, loc="upper left")
    fig.tight_layout()
    out = os.path.join(RES, "instructions_vs_expanded.png")
    fig.savefig(out)
    print("wrote", os.path.relpath(out, ROOT))


def cache_sweep():
    rows = list(csv.DictReader(open(os.path.join(RES, "cache_sweep.csv"))))
    acc = defaultdict(lambda: [0, 0])          # (algo, ways, bytes) -> [accesses, misses]
    for r in rows:
        k = (r["algorithm"], int(r["ways"]), int(r["cache_bytes"]))
        acc[k][0] += int(r["accesses"])
        acc[k][1] += int(r["misses"])
    sizes = sorted({int(r["cache_bytes"]) for r in rows})
    fig, axes = plt.subplots(1, 2, figsize=(9, 4.4), dpi=200, sharey=True)
    for ax, ways, title in zip(axes, (1, 4), ("Direct mapped", "4-way set associative")):
        style(ax)
        for (key, name), color, mk in zip(ALGOS, COLORS, MARKERS):
            pts = [(s, acc[(key, ways, s)]) for s in sizes if acc[(key, ways, s)][0]]
            if not pts:
                continue
            xs = [s for s, _ in pts]
            ys = [100 * (a - m) / a for _, (a, m) in pts]
            ax.plot(xs, ys, color=color, linewidth=2, marker=mk, markersize=5,
                    markeredgecolor="white", label=name)
        ax.set_xscale("log", base=2)
        ax.set_xticks(sizes)
        ax.set_xticklabels([f"{s} B" if s < 1024 else f"{s // 1024} KB" for s in sizes])
        ax.set_xlim(sizes[0] / 1.3, sizes[-1] * 1.3)
        ax.set_title(title, loc="left", fontsize=10, color=INK)
        ax.set_xlabel("cache size (4-word blocks, LRU)", color=INK2)
    axes[0].set_ylabel("data cache hit rate (%)", color=INK2)
    axes[0].legend(frameon=False, fontsize=8, loc="lower right")
    fig.suptitle("Hit rate vs cache size: 128 B (MARS's default) is smaller than one step's working set",
                 x=0.02, ha="left", fontsize=11, color=INK)
    fig.tight_layout()
    out = os.path.join(RES, "cache_sweep.png")
    fig.savefig(out)
    print("wrote", os.path.relpath(out, ROOT))


if __name__ == "__main__":
    instructions_vs_expanded()
    cache_sweep()
