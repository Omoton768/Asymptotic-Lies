"""Python reference for the MIPS search.

Two independent versions of each algorithm:
  search()    shaped like the MIPS: flat arrays, our own ring buffer, stack, heap
              and deque, one loop run by search.asm's settings table. If the MIPS
              disagrees with it, the MIPS is wrong.
  textbook()  transcribed from the Quant Guild reference (algorithms.py).

Cross-check them on every maze plus random grids:
  python3 harness/ref_search.py

Rules both versions share with the MIPS:
  - neighbor order up, down, left, right (offsets -32, +32, -1, +1)
  - a step costs the weight of the cell entered; the start cell is free
  - goal test on pop, not on push
  - "expanded" doesn't count stale duplicates skipped by the closed check
  - "peak" is the most frontier entries at once, stale duplicates included
"""

from __future__ import annotations

import heapq
import itertools
import os
import random
import sys
from collections import deque

COLS = 32
N = 1024
WALL = -1
INF = 0x3FFFFFFF

ALGOS = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs", "dp"]

# Same knobs as algo_table in search.asm.
#   cost    unit = 1 (BFS), zero = 0 (DFS keeps the first parent it finds),
#           terrain = weight of the cell entered
#   gprio   priority includes g (Dijkstra, A*)
#   h       0 none, 1 Manhattan (Greedy), 2 Manhattan only if admissible (A*)
#   always  re-push a seen cell even if g didn't improve (DFS, so the newest
#           sighting is explored first)
SETTINGS = {
    "bfs":      dict(frontier="queue", cost="unit",    gprio=0, h=0, always=0),
    "dfs":      dict(frontier="stack", cost="zero",    gprio=0, h=0, always=1),
    "dijkstra": dict(frontier="heap",  cost="terrain", gprio=1, h=0, always=0),
    "astar":    dict(frontier="heap",  cost="terrain", gprio=1, h=2, always=0),
    "greedy":   dict(frontier="heap",  cost="terrain", gprio=0, h=1, always=0),
    "01bfs":    dict(frontier="deque", cost="terrain", gprio=1, h=0, always=0),
}

RING = 4096          # queue / deque capacity (power of two)
SEQ_BITS = 12        # heap key = (priority << 12) | push sequence number


class Result:
    def __init__(self):
        self.order: list[int] = []   # cells in the order they were expanded
        self.path: list[int] = []    # start .. goal, empty if no path
        self.status = "nopath"
        self.expanded = 0
        self.peak = 0
        self.steps = 0               # moves along the path
        self.cost = 0                # sum of entered-cell weights

    def summary(self) -> dict:
        return dict(status=self.status, expanded=self.expanded, peak=self.peak,
                    steps=self.steps, cost=self.cost)


def enforce_border(terrain: list[int]) -> list[int]:
    """Make the outer ring wall, like search.asm does at init."""
    t = list(terrain)
    for i in range(COLS):
        t[i] = t[N - COLS + i] = WALL
        t[i * COLS] = t[i * COLS + COLS - 1] = WALL
    return t


def neighbor_offsets(moves: int) -> list[int]:
    # moves 0: up, down, left, right. moves 1: down, right only (same relative order).
    return [-COLS, COLS, -1, 1] if moves == 0 else [COLS, 1]


def manhattan(cell: int, goal: int) -> int:
    return abs((cell >> 5) - (goal >> 5)) + abs((cell & 31) - (goal & 31))


def finish_path(res: Result, terrain, parent, start, goal) -> None:
    path = [goal]
    cost = 0
    c = goal
    while c != start:
        cost += terrain[c]
        c = parent[c]
        path.append(c)
    path.reverse()
    res.path = path
    res.steps = len(path) - 1
    res.cost = cost
    res.status = "found"


# --------------------------------------------------------------------------
# Version 1: the one-loop search, shaped like search.asm
# --------------------------------------------------------------------------
def search(terrain: list[int], start: int, goal: int, algo: str, moves: int = 0) -> Result:
    if algo == "dp":
        return dp_sweep(terrain, start, goal)
    cfg = SETTINGS[algo]
    t = enforce_border(terrain)
    res = Result()
    if t[start] == WALL or t[goal] == WALL:
        return res

    g = [INF] * N
    parent = [-1] * N
    closed = [0] * N
    offsets = neighbor_offsets(moves)
    min_w = min(v for v in t if v != WALL)
    use_h = 1 if cfg["h"] == 1 or (cfg["h"] == 2 and min_w >= 1) else 0

    # frontier state (each run uses one kind)
    buf = [0] * RING
    head = tail = 0           # queue / deque
    top = 0                   # stack
    hkey: list[int] = []      # heap keys (array-backed binary heap)
    hcell: list[int] = []
    seq = 0

    def push(cell: int, prio: int, step: int) -> None:
        nonlocal head, tail, top, seq
        kind = cfg["frontier"]
        if kind == "queue":
            buf[tail] = cell
            tail = (tail + 1) & (RING - 1)
        elif kind == "stack":
            buf[top] = cell
            top += 1
        elif kind == "deque":
            if step == 0:
                head = (head - 1) & (RING - 1)
                buf[head] = cell
            else:
                buf[tail] = cell
                tail = (tail + 1) & (RING - 1)
        else:
            key = (prio << SEQ_BITS) | seq
            seq += 1
            i = len(hkey)
            hkey.append(key)
            hcell.append(cell)
            while i > 0:                       # sift up
                p = (i - 1) >> 1
                if hkey[p] <= key:
                    break
                hkey[i], hcell[i] = hkey[p], hcell[p]
                i = p
            hkey[i], hcell[i] = key, cell

    def pop() -> int:
        nonlocal head, top
        kind = cfg["frontier"]
        if kind in ("queue", "deque"):
            if head == tail:
                return -1
            cell = buf[head]
            head = (head + 1) & (RING - 1)
            return cell
        if kind == "stack":
            if top == 0:
                return -1
            top -= 1
            return buf[top]
        if not hkey:
            return -1
        cell = hcell[0]
        last_k, last_c = hkey.pop(), hcell.pop()
        n = len(hkey)
        if n:
            i = 0
            while True:                        # sift down
                c = 2 * i + 1
                if c >= n:
                    break
                if c + 1 < n and hkey[c + 1] < hkey[c]:
                    c += 1
                if hkey[c] >= last_k:
                    break
                hkey[i], hcell[i] = hkey[c], hcell[c]
                i = c
            hkey[i], hcell[i] = last_k, last_c
        return cell

    def step_cost(cell: int) -> int:
        return {"unit": 1, "zero": 0, "terrain": t[cell]}[cfg["cost"]]

    def priority(cell: int, gval: int) -> int:
        p = gval if cfg["gprio"] else 0
        if use_h:
            p += manhattan(cell, goal)
        return p

    g[start] = 0
    push(start, priority(start, 0), 0)
    count = 1
    res.peak = 1

    while True:
        cur = pop()
        if cur < 0:
            res.status = "nopath"
            return res
        count -= 1
        if closed[cur]:
            continue                            # stale duplicate
        closed[cur] = 1
        res.expanded += 1
        res.order.append(cur)
        if cur == goal:
            finish_path(res, t, parent, start, goal)
            return res
        for d in offsets:
            n = cur + d
            if t[n] == WALL or closed[n]:
                continue
            ng = g[cur] + step_cost(n)
            if ng < g[n]:
                g[n] = ng
                parent[n] = cur
            elif not cfg["always"]:
                continue
            push(n, priority(n, ng), step_cost(n))
            count += 1
            res.peak = max(res.peak, count)


def dp_sweep(terrain: list[int], start: int, goal: int) -> Result:
    """Right/down-only cheapest path by DP over the start-goal rectangle, row by row
    like dp.asm. No path if the goal is above or left of the start."""
    t = enforce_border(terrain)
    res = Result()
    sr, sc, gr, gc = start >> 5, start & 31, goal >> 5, goal & 31
    if t[start] == WALL or t[goal] == WALL or sr > gr or sc > gc:
        return res
    g = [INF] * N
    parent = [-1] * N
    g[start] = 0
    for r in range(sr, gr + 1):
        for c in range(sc, gc + 1):
            i = r * COLS + c
            if t[i] == WALL:
                continue
            if i != start:
                up, left = g[i - COLS], g[i - 1]
                if left < up:
                    best, par = left, i - 1
                else:
                    best, par = up, i - COLS
                if best >= INF:
                    continue
                g[i] = best + t[i]
                parent[i] = par
            res.expanded += 1
            res.order.append(i)
    if g[goal] < INF:
        finish_path(res, t, parent, start, goal)
    return res


# --------------------------------------------------------------------------
# Version 2: transcription of the Quant Guild reference (algorithms.py)
# --------------------------------------------------------------------------
def textbook(terrain: list[int], start: int, goal: int, algo: str, moves: int = 0) -> Result:
    t = enforce_border(terrain)
    res = Result()
    if t[start] == WALL or t[goal] == WALL:
        return res
    offsets = neighbor_offsets(moves)

    def neighbors(cell):
        for d in offsets:
            n = cell + d
            if t[n] != WALL:
                yield n

    def done(came_from):
        path = [goal]
        node = goal
        while node != start:
            node = came_from[node]
            path.append(node)
        path.reverse()
        res.path = path
        res.steps = len(path) - 1
        res.cost = sum(t[c] for c in path[1:])
        res.status = "found"

    if algo == "bfs":
        frontier = deque([start])
        came_from = {}
        visited = {start}
        res.peak = 1
        while frontier:
            cur = frontier.popleft()
            res.expanded += 1
            res.order.append(cur)
            if cur == goal:
                done(came_from)
                return res
            for nb in neighbors(cur):
                if nb not in visited:
                    visited.add(nb)
                    came_from[nb] = cur
                    frontier.append(nb)
            res.peak = max(res.peak, len(frontier))
        return res

    if algo == "dfs":
        frontier = [start]
        came_from = {}
        visited = set()
        res.peak = 1
        while frontier:
            cur = frontier.pop()
            if cur in visited:
                continue
            visited.add(cur)
            res.expanded += 1
            res.order.append(cur)
            if cur == goal:
                done(came_from)
                return res
            for nb in neighbors(cur):
                if nb not in visited:
                    came_from.setdefault(nb, cur)
                    frontier.append(nb)
            res.peak = max(res.peak, len(frontier))
        return res

    if algo == "01bfs":
        # Not in the Quant Guild code: textbook 0-1 BFS with lazy deletion.
        dist = {start: 0}
        came_from = {}
        dq = deque([start])
        closed = set()
        res.peak = 1
        while dq:
            cur = dq.popleft()
            if cur in closed:
                continue
            closed.add(cur)
            res.expanded += 1
            res.order.append(cur)
            if cur == goal:
                done(came_from)
                return res
            for nb in neighbors(cur):
                if nb in closed:
                    continue
                nd = dist[cur] + t[nb]
                if nd < dist.get(nb, INF):
                    dist[nb] = nd
                    came_from[nb] = cur
                    if t[nb] == 0:
                        dq.appendleft(nb)
                    else:
                        dq.append(nb)
            res.peak = max(res.peak, len(dq))
        return res

    # Dijkstra, A* and Greedy share the heap loop below
    min_w = min(v for v in t if v != WALL)

    def h(cell):
        return manhattan(cell, goal)

    if algo == "dijkstra":
        prio = lambda cell, gv: gv
    elif algo == "astar":
        # Unlike the reference, skip Manhattan when a 0-cost cell exists,
        # since it can overestimate there.
        prio = (lambda cell, gv: gv + h(cell)) if min_w >= 1 else (lambda cell, gv: gv)
    elif algo == "greedy":
        prio = lambda cell, gv: h(cell)
    else:
        raise ValueError(algo)
    counter = itertools.count()
    g_score = {start: 0}
    came_from = {}
    heap = [(prio(start, 0), next(counter), start)]
    closed = set()
    res.peak = 1
    while heap:
        _, _, cur = heapq.heappop(heap)
        if cur in closed:
            continue
        closed.add(cur)
        res.expanded += 1
        res.order.append(cur)
        if cur == goal:
            done(came_from)
            return res
        base = g_score[cur]
        for nb in neighbors(cur):
            if nb in closed:
                continue
            tg = base + t[nb]
            if tg < g_score.get(nb, INF):
                g_score[nb] = tg
                came_from[nb] = cur
                heapq.heappush(heap, (prio(nb, tg), next(counter), nb))
        res.peak = max(res.peak, len(heap))
    return res


# --------------------------------------------------------------------------
# Self-test
# --------------------------------------------------------------------------
def _random_grid(rng: random.Random) -> tuple[list[int], int, int]:
    t = [WALL] * N
    wall_frac = rng.choice([0.0, 0.1, 0.25, 0.35])
    kind = rng.choice(["unit", "w19", "w01"])
    for r in range(1, 31):
        for c in range(1, 31):
            if rng.random() < wall_frac:
                continue
            t[r * COLS + c] = {"unit": 1, "w19": rng.randint(1, 9), "w01": rng.randint(0, 1)}[kind]
    open_cells = [i for i in range(N) if t[i] != WALL]
    s, g = rng.choice(open_cells), rng.choice(open_cells)
    return t, s, g


def _same(a: Result, b: Result) -> bool:
    return (a.order == b.order and a.path == b.path and a.summary() == b.summary())


def self_test(maze_dir: str, trials: int = 300) -> int:
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
    from gen_maze import read_bin  # noqa: E402

    cases = []
    for name in sorted(os.listdir(maze_dir)):
        if name.endswith(".bin"):
            cases.append((name, *read_bin(os.path.join(maze_dir, name))))
    rng = random.Random(1)
    for k in range(trials):
        cases.append((f"random{k}", *_random_grid(rng)))

    bad = 0
    for name, t, s, g in cases:
        for algo in ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs"]:
            if algo == "01bfs" and any(v > 1 for v in t):
                continue
            for moves in (0, 1):
                a = search(t, s, g, algo, moves)
                b = textbook(t, s, g, algo, moves)
                if not _same(a, b):
                    bad += 1
                    print(f"MISMATCH {name} {algo} moves={moves}: {a.summary()} vs {b.summary()}")
        # cost checks the head-to-head comparisons rely on
        dj = search(t, s, g, "dijkstra")
        for other in ("astar",) + (("01bfs",) if all(v <= 1 for v in t) else ()):
            o = search(t, s, g, other)
            if (o.status, o.cost) != (dj.status, dj.cost):
                bad += 1
                print(f"COST {name} {other}: {o.cost} vs dijkstra {dj.cost}")
        dpr, djr = dp_sweep(t, s, g), search(t, s, g, "dijkstra", moves=1)
        if (dpr.status, dpr.cost) != (djr.status, djr.cost):
            bad += 1
            print(f"DP {name}: {dpr.status}/{dpr.cost} vs right/down dijkstra {djr.status}/{djr.cost}")
    print(f"{len(cases)} grids checked, {bad} mismatches")
    return 1 if bad else 0


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    sys.exit(self_test(os.path.join(here, "..", "src", "mazes")))


# --------------------------------------------------------------------------
# Checks for the optimized builds (harness/ablation.py, compare.py)
# --------------------------------------------------------------------------
OPTIMAL = {"bfs": "steps", "dijkstra": "cost", "astar": "cost", "01bfs": "cost", "dp": "cost"}


def shortest(terrain: list[int], start: int, goal: int, moves: int, unit: bool) -> int | None:
    """Fewest steps (unit=True) or lowest cost from start to goal, None if unreachable."""
    import heapq
    t = enforce_border(terrain)
    if t[start] == WALL or t[goal] == WALL:
        return None
    dist = {start: 0}
    pq = [(0, start)]
    while pq:
        d, c = heapq.heappop(pq)
        if c == goal:
            return d
        if d > dist.get(c, INF):
            continue
        for o in neighbor_offsets(moves):
            n = c + o
            if t[n] == WALL:
                continue
            nd = d + (1 if unit else t[n])
            if nd < dist.get(n, INF):
                dist[n] = nd
                heapq.heappush(pq, (nd, n))
    return None


def verify_path_optimal(terrain, start, goal, algo, moves, status, path, cost) -> list[str]:
    """Problems with a reported result, allowing any frontier or tie order.

    Checks the path is a legal walk through open cells, its cost matches, "no path" means
    unreachable, and the algorithms in OPTIMAL are optimal. DP always moves right/down.
    """
    t = enforce_border(terrain)
    mv = 1 if algo == "dp" else moves
    best_cost = shortest(terrain, start, goal, mv, unit=False)
    probs = []
    if status == "nopath":
        if best_cost is not None:
            probs.append(f"reported no path, but the goal is reachable (cost {best_cost})")
        return probs
    if status != "found":
        return [f"status {status!r}"]
    if best_cost is None:
        return ["reported a path, but the goal is unreachable"]
    if not path or path[0] != start or path[-1] != goal:
        return [f"path doesn't run from start {start} to goal {goal}"]
    offs = set(neighbor_offsets(mv))
    for a, b in zip(path, path[1:]):
        if b - a not in offs or (abs(b - a) == 1 and (a >> 5) != (b >> 5)):
            probs.append(f"illegal step {a} -> {b}")
            break
        if t[b] == WALL:
            probs.append(f"path enters wall cell {b}")
            break
    real = sum(t[c] for c in path[1:])
    if real != cost:
        probs.append(f"reported cost {cost}, path's cells sum to {real}")
    kind = OPTIMAL.get(algo)
    if kind == "steps":
        best = shortest(terrain, start, goal, mv, unit=True)
        if len(path) - 1 != best:
            probs.append(f"{len(path) - 1} steps, fewest possible is {best}")
    elif kind == "cost" and real != best_cost:
        probs.append(f"cost {real}, cheapest possible is {best_cost}")
    return probs


def push_stats(terrain: list[int], start: int, goal: int, algo: str, moves: int = 0) -> dict:
    """How close a heap search (Dijkstra, A*, Greedy) gets to the optimized frontiers' limits.

    Replays it with heapq on (priority, push number), same pop order as heap.asm.
      4-ary heap: pushes < 4096 (12-bit counter), max_priority < 1024 (10-bit field)
      Dial: min/max_span (priority minus last popped) in 0..15; max_bucket is the most
      entries at one priority at once (a bucket holds 1024)
    """
    import heapq
    cfg = SETTINGS[algo]
    t = enforce_border(terrain)
    out = dict(pushes=0, max_priority=0, min_span=0, max_span=0, max_bucket=0)
    if cfg["frontier"] != "heap" or t[start] == WALL or t[goal] == WALL:
        return out
    min_w = min(v for v in t if v != WALL)
    use_h = 1 if cfg["h"] == 1 or (cfg["h"] == 2 and min_w >= 1) else 0
    g = [INF] * N
    closed = [0] * N
    live: dict[int, int] = {}
    pq: list[tuple[int, int, int]] = []
    seq = 0
    last = None

    def prio(cell, gv):
        return (gv if cfg["gprio"] else 0) + (manhattan(cell, goal) if use_h else 0)

    def push(cell, p):
        nonlocal seq
        heapq.heappush(pq, (p, seq, cell))
        seq += 1
        out["pushes"] += 1
        out["max_priority"] = max(out["max_priority"], p)
        if last is not None:
            out["min_span"] = min(out["min_span"], p - last)
            out["max_span"] = max(out["max_span"], p - last)
        live[p] = live.get(p, 0) + 1
        out["max_bucket"] = max(out["max_bucket"], live[p])

    g[start] = 0
    push(start, prio(start, 0))
    while pq:
        p, _, cur = heapq.heappop(pq)
        live[p] -= 1
        last = p
        if closed[cur]:
            continue
        closed[cur] = 1
        if cur == goal:
            break
        for d in neighbor_offsets(moves):
            n = cur + d
            if t[n] == WALL or closed[n]:
                continue
            ng = g[cur] + t[n]
            if ng < g[n]:
                g[n] = ng
                push(n, prio(n, ng))
    return out
