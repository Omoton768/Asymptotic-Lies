"""Charts for the optimization ladder, from harness/ablation.py's output.

  python3 harness/ablation.py
  python3 harness/ablation.py --l1 256,4,1 --no-l2 --out results/ablation_4k --rungs r1,r2,r5,r6
  python3 harness/quant_plots.py

Writes to results/:
  cycle_breakdown.png     estimated cycles per rung for each algorithm: instructions, miss stalls, mispredicts
  hardware_crossover.png  baseline cycles per algorithm as the DRAM penalty grows, one panel per maze
  conflict_heatmap.png    L1 misses per set on a 4 KB direct-mapped cache, plus the 3C split
                          (needs results/ablation_4k.json)
  tail_latency.png        cycles per frontier pop (p50, p95, p99, max) by rung
Totals are summed over the mazes. Every rung of an algorithm expands the same cells (ablation.py
checks that), so the totals compare like for like.
"""
import json
import os
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.colors import LinearSegmentedColormap  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
RES = os.path.join(ROOT, "results")
INK, INK2, GRID = "#1f1f1e", "#5f5e5a", "#e4e3df"
# Fixed color order, used for the parts of a cycle count or for algorithms.
SLOT = ["#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300", "#6250d6"]
MARKERS = ["o", "s", "^", "D", "v", "P", "X"]
ALGO_ORDER = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs", "dp"]
ALGO_NAME = {"bfs": "BFS", "dfs": "DFS", "dijkstra": "Dijkstra", "astar": "A*", "greedy": "Greedy",
             "01bfs": "0-1 BFS", "dp": "DP sweep", "dijkstra rd": "Dijkstra (right/down)"}
BLUES = LinearSegmentedColormap.from_list("blues", ["#f7fafe", "#cde2fb", "#86b6ef", "#3987e5",
                                                    "#1c5cab", "#0d366b"])


def style(ax):
    ax.spines[["top", "right"]].set_visible(False)
    ax.spines[["left", "bottom"]].set_color(GRID)
    ax.tick_params(colors=INK2, labelsize=8)
    ax.grid(True, axis="y", color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)


def load(name):
    path = os.path.join(RES, name)
    if not os.path.exists(path):
        return None
    with open(path) as f:
        return json.load(f)


def rung_order(data):
    return [r["key"] for r in data["config"]["rungs"]]


def short(data, key):
    lab = next(r["label"] for r in data["config"]["rungs"] if r["key"] == key)
    return lab.replace(" + ", "\n+ ", 1) if len(lab) > 14 else lab


def totals(runs, algo, key, fields):
    rs = [r for r in runs if r["algorithm"] == algo and r["rung"] == key and "ic" in r]
    return {f: sum(r.get(f, 0) for r in rs) for f in fields}, len(rs)


def cycle_breakdown(data):
    pen = data["runs"][0].get("penalties", [12, 100, 15])  # cycle penalties: L1 miss, DRAM, mispredict
    p1, pd, pb = pen
    has_l2 = data["config"].get("l2") is not None
    algos = [a for a in ["bfs", "dijkstra", "astar", "dp"] if any(r["algorithm"] == a for r in data["runs"])]
    fig, axes = plt.subplots(1, len(algos), figsize=(3.4 * len(algos), 4.6), dpi=200, squeeze=False)
    parts = (["instructions", f"L1 misses x {p1}", f"DRAM (L2 misses) x {pd}", f"mispredicts x {pb}"]
             if has_l2 else ["instructions", f"misses x {pd}", f"mispredicts x {pb}"])
    for ax, algo in zip(axes[0], algos):
        style(ax)
        keys = [k for k in rung_order(data) if k.startswith("r") and any(r["algorithm"] == algo and r["rung"] == k for r in data["runs"])]
        xs = range(len(keys))
        bottoms = [0.0] * len(keys)
        for i, part in enumerate(parts):
            vals = []
            for k in keys:
                tot, _ = totals(data["runs"], algo, k, ["ic", "l1_misses", "l2_misses", "branch_mispred"])
                if has_l2:
                    v = [tot["ic"], tot["l1_misses"] * p1, tot["l2_misses"] * pd, tot["branch_mispred"] * pb][i]
                else:
                    v = [tot["ic"], tot["l1_misses"] * pd, tot["branch_mispred"] * pb][i]
                vals.append(v / 1e3)
            ax.bar(xs, vals, bottom=bottoms, color=SLOT[i], width=0.62, edgecolor="white", linewidth=1,
                   label=part)
            bottoms = [b + v for b, v in zip(bottoms, vals)]
        for x, b in zip(xs, bottoms):
            ax.annotate(f"{b:,.0f}k", (x, b), xytext=(0, 3), textcoords="offset points", ha="center",
                        fontsize=7, color=INK)
        ax.set_xticks(list(xs))
        ax.set_xticklabels([k.upper() for k in keys], fontsize=8, rotation=0)
        ax.set_title(ALGO_NAME.get(algo, algo), loc="left", fontsize=10, color=INK)
    axes[0][0].set_ylabel("estimated cycles (thousands), all mazes", color=INK2)
    axes[0][-1].legend(frameon=False, fontsize=7, loc="upper right")
    l1 = data["config"]["l1"]
    s, w, k = (int(x) for x in l1.split(","))
    fig.suptitle(f"Estimated cycles per rung, all mazes ({s * w * 4} B L1, {k}-way"
                 + (f", plus a {int(data['config']['l2'].split(',')[0]) * w * 4 * int(data['config']['l2'].split(',')[1])} B L2)" if has_l2 else ")"),
                 x=0.01, ha="left", fontsize=11, color=INK)
    fig.tight_layout()
    fig.savefig(os.path.join(RES, "cycle_breakdown.png"))
    plt.close(fig)
    print("wrote results/cycle_breakdown.png")


def hardware_crossover(data):
    pen = data["runs"][0].get("penalties", [12, 100, 15])
    p1, _, pb = pen
    has_l2 = data["config"].get("l2") is not None
    mazes = [m for m in ["open", "weighted", "perfect"] if any(r["maze"] == m for r in data["runs"])]
    algos = ["bfs", "dfs", "dijkstra", "astar", "greedy"]
    P = list(range(0, 201, 5))
    fig, axes = plt.subplots(1, len(mazes), figsize=(4.2 * len(mazes), 4.2), dpi=200, squeeze=False, sharey=False)
    for ax, maze in zip(axes[0], mazes):
        style(ax)
        ax.grid(True, axis="x", color=GRID, linewidth=0.8)
        for i, algo in enumerate(algos):
            r = next((x for x in data["runs"] if x["maze"] == maze and x["algorithm"] == algo
                      and x["rung"] == "r0" and "ic" in x), None)
            if not r:
                continue
            if has_l2:
                ys = [(r["ic"] + r["l1_misses"] * p1 + r["l2_misses"] * p + r["branch_mispred"] * pb) / 1e3 for p in P]
            else:
                ys = [(r["ic"] + r["l1_misses"] * p + r["branch_mispred"] * pb) / 1e3 for p in P]
            ax.plot(P, ys, color=SLOT[i], linewidth=2, marker=MARKERS[i], markevery=8, markersize=5,
                    markeredgecolor="white", label=ALGO_NAME[algo])
        ax.set_title(maze.upper(), loc="left", fontsize=10, color=INK)
        ax.set_xlabel("DRAM penalty (cycles per L2 miss)" if has_l2 else "miss penalty (cycles)", color=INK2)
    axes[0][0].set_ylabel("estimated cycles (thousands), baseline build", color=INK2)
    axes[0][0].legend(frameon=False, fontsize=8, loc="upper left")
    fig.suptitle("As memory gets slower, the instruction-count ranking stops being the time ranking",
                 x=0.01, ha="left", fontsize=11, color=INK)
    fig.tight_layout()
    fig.savefig(os.path.join(RES, "hardware_crossover.png"))
    plt.close(fig)
    print("wrote results/hardware_crossover.png")


def conflict_heatmap(data4k, algo="bfs", maze="weighted"):
    runs = [r for r in data4k["runs"] if r["algorithm"] == algo and r["maze"] == maze and "set_misses" in r]
    keys = [k for k in rung_order(data4k) if any(r["rung"] == k for r in runs)]
    if not keys:
        return
    rows = [next(r for r in runs if r["rung"] == k) for k in keys]
    fig, (ax, bx) = plt.subplots(1, 2, figsize=(11, 0.75 * len(keys) + 1.8), dpi=200,
                                 gridspec_kw=dict(width_ratios=[3.2, 1]))
    heat = [r["set_misses"] for r in rows]
    im = ax.imshow(heat, aspect="auto", cmap=BLUES, interpolation="nearest")
    ax.set_yticks(range(len(keys)))
    ax.set_yticklabels([short(data4k, k).replace("\n", " ") for k in keys], fontsize=7)
    ax.set_xlabel(f"L1 set index ({len(heat[0])} sets of one 16-byte line)", color=INK2)
    ax.tick_params(colors=INK2, labelsize=7)
    cb = fig.colorbar(im, ax=ax, fraction=0.03, pad=0.01)
    cb.set_label("misses", color=INK2, fontsize=8)
    cb.ax.tick_params(labelsize=7, colors=INK2)
    ax.set_title(f"Misses per set, {ALGO_NAME[algo]} on {maze.upper()} (4 KB direct mapped)",
                 loc="left", fontsize=10, color=INK)
    style(bx)
    ys = range(len(keys))
    left = [0] * len(keys)
    for i, part in enumerate(["compulsory", "conflict", "capacity"]):
        vals = [r.get(part, 0) for r in rows]
        bx.barh(ys, vals, left=left, color=SLOT[i], height=0.6, edgecolor="white", linewidth=1, label=part)
        left = [a + b for a, b in zip(left, vals)]
    bx.set_yticks(list(ys))
    bx.set_yticklabels([])
    bx.invert_yaxis()
    bx.grid(True, axis="x", color=GRID)
    bx.grid(False, axis="y")
    bx.set_xlabel("L1 misses", color=INK2)
    bx.legend(frameon=False, fontsize=7, loc="lower right")
    bx.set_title("3C split", loc="left", fontsize=10, color=INK)
    fig.tight_layout()
    fig.savefig(os.path.join(RES, "conflict_heatmap.png"))
    plt.close(fig)
    print("wrote results/conflict_heatmap.png")


def tail_latency(data, maze="weighted"):
    algos = [a for a in ["bfs", "dijkstra", "astar"] if any(r["algorithm"] == a for r in data["runs"])]
    fig, axes = plt.subplots(1, len(algos), figsize=(3.8 * len(algos), 4.2), dpi=200, squeeze=False)
    stats = ["p50_step", "p95_step", "p99_step", "max_step"]
    names = ["p50", "p95", "p99", "max"]
    for ax, algo in zip(axes[0], algos):
        style(ax)
        rs = [r for r in data["runs"] if r["algorithm"] == algo and r["maze"] == maze and "p50_step" in r]
        keys = [k for k in rung_order(data) if k.startswith("r") and any(r["rung"] == k for r in rs)]
        for i, (st, nm) in enumerate(zip(stats, names)):
            ys = [next(r for r in rs if r["rung"] == k)[st] for k in keys]
            ax.plot(range(len(keys)), ys, color=SLOT[i], marker=MARKERS[i], linewidth=1.5, markersize=5,
                    markeredgecolor="white", label=nm)
        ax.set_xticks(range(len(keys)))
        ax.set_xticklabels([k.upper() for k in keys], fontsize=8)
        ax.set_yscale("log")
        ax.set_title(ALGO_NAME[algo], loc="left", fontsize=10, color=INK)
    axes[0][0].set_ylabel(f"estimated cycles per frontier pop ({maze.upper()}, log scale)", color=INK2)
    axes[0][0].legend(frameon=False, fontsize=8, loc="upper right")
    fig.suptitle("Per-step latency: the median and the tail", x=0.01, ha="left", fontsize=11, color=INK)
    fig.tight_layout()
    fig.savefig(os.path.join(RES, "tail_latency.png"))
    plt.close(fig)
    print("wrote results/tail_latency.png")


def main():
    data = load("ablation.json")
    if not data:
        sys.exit("run python3 harness/ablation.py first (results/ablation.json is missing)")
    cycle_breakdown(data)
    hardware_crossover(data)
    tail_latency(data)
    d4 = load("ablation_4k.json")
    if d4:
        conflict_heatmap(d4)
    else:
        print("(skipped conflict_heatmap.png: run ablation.py --l1 256,4,1 --no-l2 --out results/ablation_4k)")


if __name__ == "__main__":
    main()
