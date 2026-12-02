"""Plays the real game (src/demo.asm) in MARS and checks everything it does.

  python3 harness/test_game.py              every algorithm x every layout, plus the feature tests
  python3 harness/test_game.py --quick      3 algorithms x 3 layouts, plus the feature tests
  python3 harness/test_game.py --seed 7     different random walls (default seed 1)
  python3 harness/test_game.py --shots DIR  also save a screenshot after every scored run

It drives harness/DemoDriver.java turn by turn (keys in, memory out), so it tests the
demo exactly as a player uses it: the keyboard path, the frame loop, game.asm's rules,
the panel's numbers and game_scores.csv.

Rounds (every algorithm on every layout, and a random maze): the baseline run is checked
against the Python reference (status, cells expanded, path steps, the baseline's work and
the mini map's numbers). Then random walls go down through the real keys, some on cells
the rules forbid, some taken back, and after every key the maze and the walls-left count
are checked against a model of the rules. Then the run: status, expanded, steps, work,
score (work - baseline work, or BLOCKED), high score, the work bound (V and E match, and
pops + scans + sifts never exceed the bound), and the line it wrote to game_scores.csv.

Feature tests: the cursor stops at the border; Shift moves 4; the 30-wall budget and the
31st wall being refused; taking a wall back; start, goal and original walls are off
limits; n steps exactly one cell; r resets the run but keeps the walls; space pauses (and
time stops); speed stays within 1..64 steps per frame; keys are ignored while a baseline
plays; c clears your walls; l cycles and wraps; m makes a random maze; q quits.
"""
from __future__ import annotations

import argparse
import csv
import os
import random
import subprocess
import sys
import tempfile

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.join(ROOT, "harness"))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import compare  # noqa: E402  (graph_size, work_bound)
import ref_search as ref  # noqa: E402

ALGOS = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs", "dp"]
LAYOUTS = ["PERFECT", "LOOPS", "WIDE", "OPEN", "WEIGHTED", "ZERO-ONE", "DP"]   # names on screen (src/mazes/empty.bin is WIDE)
GAME_WALLS, STEP_PTS = 30, 2
GM_NONE, GM_BLOCKED = -2147483648, -2147483647
MAX_SPEED = 6


class Fail(Exception):
    pass


class Game:
    """One MARS process running demo.asm, driven through DemoDriver's stdin mode."""

    def __init__(self, mars: str, workdir: str, shots: str | None):
        cp = mars + os.pathsep + os.path.join(ROOT, "harness", "build")
        self.shots = shots
        self.p = subprocess.Popen(
            ["java", "-Djava.awt.headless=true", "-cp", cp, "DemoDriver",
             os.path.join(ROOT, "src", "demo.asm"), shots or workdir, "-"],
            cwd=workdir, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            text=True, bufsize=1)
        self.exited = False

    def cmd(self, line: str, allow_timeout=False) -> list[str]:
        self.p.stdin.write(line + "\n")
        self.p.stdin.flush()
        out = []
        while True:
            l = self.p.stdout.readline()
            if not l:
                raise Fail(f"MARS stopped during {line!r}: {out}")
            l = l.rstrip("\n")
            if l == "#END":
                break
            out.append(l)
        text = "\n".join(out)
        if "RUNTIME ERROR" in text:
            raise Fail(f"MIPS runtime error during {line!r}:\n{text}")
        if "TIMED OUT" in text and not allow_timeout:
            raise Fail(f"timed out: {line!r}: {text}")
        if "(exited)" in text:
            self.exited = True
        return out

    def peek(self, *labels) -> dict:
        out = self.cmd("peek:" + ",".join(labels))
        vals = {}
        for l in out[1:]:
            if " = " in l:
                k, v = l.strip().split(" = ")
                vals[k] = int(v)
        return vals

    def words(self, label: str, n: int) -> list[int]:
        out = self.cmd(f"words:{label},{n}")
        return [int(x) for x in out[1].split("=", 1)[1].split()]

    def keys(self, s: str):
        if s:
            self.cmd("k:" + s.replace(" ", "_"))

    def maze(self):
        t = self.words("terrain", 1024)
        v = self.peek("maze_start", "maze_goal")
        return t, v["maze_start"], v["maze_goal"]

    def wait_baseline(self):
        """Until the round has really started (or there's no path to play).

        demo_finished clears demo_gbase first, then pins the baseline to the mini
        map, and only then sets gm_on, so demo_gbase alone isn't enough."""
        for _ in range(4000):
            v = self.peek("demo_gbase", "gm_on", "gm_nopath")
            if v["demo_gbase"] == 0 and (v["gm_on"] or v["gm_nopath"]):
                self.cmd("run:1500000")  # the grid's redraw for the player
                return
            self.cmd("run:200000")
        raise Fail("the baseline never finished")

    def wait_run(self):
        """Until the player's run has ended and been scored (gm_last is set)."""
        self.cmd("untilnot:srch_status=0,400000000")
        for _ in range(200):
            if self.peek("gm_last")["gm_last"] != GM_NONE:
                self.cmd("run:300000")
                return
            self.cmd("run:100000")
        raise Fail("the run ended but was never scored")

    def close(self):
        try:
            if not self.exited:
                self.cmd("k:q")
        except Fail:
            pass
        self.p.stdin.close()
        self.p.wait(timeout=30)


def check(cond, msg):
    if not cond:
        raise Fail(msg)


def move_keys(frm: int, to: int) -> str:
    """Cursor keys from cell frm to cell to (Shift moves 4 at a time)."""
    dr, dc = to // 32 - frm // 32, to % 32 - frm % 32
    out = ""
    for d, big, small in ((dr, "S", "s"), (-dr, "W", "w"), (dc, "D", "d"), (-dc, "A", "a")):
        if d > 0:
            out += big * (d // 4) + small * (d % 4)
    return out


class Rules:
    """game.asm's wall rules, to check MARS against."""

    def __init__(self, orig, start, goal):
        self.orig, self.start, self.goal = orig[:], start, goal
        self.t, self.left = orig[:], GAME_WALLS

    def toggle(self, c):
        if c in (self.start, self.goal) or self.orig[c] == ref.WALL:
            return False
        if self.t[c] == ref.WALL:
            self.t[c] = self.orig[c]
            self.left += 1
            return True
        if self.left <= 0:
            return False
        self.t[c] = ref.WALL
        self.left -= 1
        return True


def last_csv(workdir):
    path = os.path.join(workdir, "game_scores.csv")
    check(os.path.exists(path), "game_scores.csv was not created")
    rows = list(csv.DictReader(open(path)))
    check(rows, "game_scores.csv has no rows")
    return rows[-1], len(rows)


def play_round(g: Game, workdir, algo, layout_name, rng, stats, label):
    """A round has just started (baseline playing). Check it, play walls, run, check."""
    g.wait_baseline()
    t0, s, goal = g.maze()
    base = ref.search(t0, s, goal, algo)
    v = g.peek("gm_on", "gm_nopath", "srch_status", "srch_expanded", "path_len", "gm_base",
               "demo_pin_exp", "demo_pin_steps", "srch_algo", "gm_left", "gm_last")
    check(v["srch_algo"] == ALGOS.index(algo), f"{label}: algorithm is {v['srch_algo']}")
    if base.status != "found":
        check(v["gm_on"] == 0 and v["gm_nopath"] == 1,
              f"{label}: reference finds no path, but gm_on={v['gm_on']} gm_nopath={v['gm_nopath']}")
        stats["nopath"] += 1
        return
    bwork = base.expanded + STEP_PTS * base.steps
    check(v["gm_on"] == 1, f"{label}: baseline found a path but no round started")
    check((v["demo_pin_exp"], v["demo_pin_steps"]) == (base.expanded, base.steps),
          f"{label}: baseline mips exp/steps {v['demo_pin_exp']}/{v['demo_pin_steps']}, "
          f"python {base.expanded}/{base.steps}")
    check(v["gm_base"] == bwork, f"{label}: base work {v['gm_base']}, expected {bwork}")
    check(v["gm_left"] == GAME_WALLS and v["gm_last"] == GM_NONE, f"{label}: round state {v}")

    # walls: mostly open cells the search touched, some forbidden cells, some take-backs
    rules = Rules(t0, s, goal)
    cur = g.peek("in_cursor")["in_cursor"]
    interior = [c for c in range(1024) if 1 <= c // 32 <= 30 and 1 <= c % 32 <= 30]
    touched = [c for c in base.order if c not in (s, goal)]
    picks = []
    for _ in range(rng.randint(3, 12)):
        r = rng.random()
        if r < 0.65 and touched:
            picks.append(rng.choice(touched))
        elif r < 0.8:
            picks.append(rng.choice([s, goal] + [c for c in interior if t0[c] == ref.WALL][:50]))
        else:
            picks.append(rng.choice(interior))
    if picks and rng.random() < 0.5:
        picks.append(picks[0])                              # take one back
    for c in picks:
        g.keys(move_keys(cur, c) + "x")
        cur = c
        rules.toggle(c)
        t_now, _, _ = g.maze()
        left = g.peek("gm_left")["gm_left"]
        check(t_now == rules.t, f"{label}: maze after x on cell {c} differs from the rules")
        check(left == rules.left, f"{label}: walls left {left}, rules say {rules.left}")
    check(g.peek("in_cursor")["in_cursor"] == cur, f"{label}: cursor not where the keys put it")

    # run and score
    g.keys(" ")
    g.wait_run()
    want = ref.search(rules.t, s, goal, algo)
    v = g.peek("srch_status", "srch_expanded", "path_len", "gm_last", "gm_wlast", "gm_high",
               "srch_pops", "srch_scans", "srch_sifts", "graph_v", "graph_e")
    status = {1: "found", 2: "nopath"}[v["srch_status"]]
    check(status == want.status and v["srch_expanded"] == want.expanded and v["path_len"] == want.steps,
          f"{label}: run mips {status}/{v['srch_expanded']}/{v['path_len']}, "
          f"python {want.status}/{want.expanded}/{want.steps}")
    work = want.expanded + STEP_PTS * want.steps
    if want.status == "found":
        check(v["gm_last"] == work - bwork, f"{label}: score {v['gm_last']}, expected {work - bwork}")
        check(v["gm_wlast"] == work, f"{label}: your work {v['gm_wlast']}, expected {work}")
        stats["high"] = max(stats["high"], work - bwork)
        stats["scores"].append(work - bwork)
    else:
        check(v["gm_last"] == GM_BLOCKED, f"{label}: blocked run shows {v['gm_last']}")
        stats["blocked"] += 1
    check(v["gm_high"] == stats["high"], f"{label}: high score {v['gm_high']}, expected {stats['high']}")
    gs = compare.graph_size(rules.t, s, goal, 0)
    check((v["graph_v"], v["graph_e"]) == (gs["v"], gs["e"]),
          f"{label}: V/E mips {v['graph_v']}/{v['graph_e']}, python {gs['v']}/{gs['e']}")
    ops, bound = v["srch_pops"] + v["srch_scans"] + v["srch_sifts"], compare.work_bound(algo, gs)
    check(ops <= bound, f"{label}: work {ops} exceeds its bound {bound}")
    row, n = last_csv(workdir)
    stats["csv_rows"] += 1
    check(n == stats["csv_rows"], f"{label}: game_scores.csv has {n} rows, expected {stats['csv_rows']}")
    exp_row = dict(algorithm=algo, maze=layout_name, walls_used=str(GAME_WALLS - rules.left),
                   status=want.status, expanded=str(want.expanded), path_steps=str(want.steps),
                   work=str(work), score=str(work - bwork) if want.status == "found" else "",
                   baseline_expanded=str(base.expanded), baseline_steps=str(base.steps),
                   baseline_work=str(bwork))
    check(row == exp_row, f"{label}: csv row {row}\n     expected {exp_row}")
    if g.shots:
        g.cmd(f"shot:{label.replace(' ', '_')}")
    stats["rounds"] += 1
    stats["walls"] += GAME_WALLS - rules.left


def rounds(mars, algos, layouts, seed, shots) -> tuple[int, int]:
    rng = random.Random(seed)
    stats = dict(rounds=0, nopath=0, blocked=0, walls=0, high=0, scores=[], csv_rows=0)
    fails = 0
    with tempfile.TemporaryDirectory() as wd:
        g = Game(mars, wd, shots)
        try:
            g.wait_baseline()                   # the opening round (A* on LOOPS)
            g.keys("+" * MAX_SPEED)
            for li, lname in enumerate(LAYOUTS):
                if lname not in layouts:
                    continue
                while g.peek("demo_layout")["demo_layout"] != li:
                    g.keys("l")
                    g.wait_baseline()
                for algo in algos:
                    label = f"{lname} {algo}"
                    g.keys(str(ALGOS.index(algo) + 1))      # new round with this algorithm
                    try:
                        play_round(g, wd, algo, lname, rng, stats, label)
                        print(f"  ok  round  {label}")
                    except Fail as e:
                        fails += 1
                        print(f"FAIL  round  {e}")
                        if g.exited or "MIPS runtime error" in str(e) or "MARS stopped" in str(e):
                            return fails, stats["rounds"]
            for i in range(2):                  # random mazes (m), then an algorithm on it
                g.keys("m")
                g.wait_baseline()
                check(g.peek("demo_layout")["demo_layout"] == 7, "m: layout is not RANDOM")
                algo = algos[(i + 1) % len(algos)]
                g.keys(str(ALGOS.index(algo) + 1))   # new round, same random maze
                try:
                    play_round(g, wd, algo, "RANDOM", rng, stats, f"RANDOM #{i + 1}")
                    print(f"  ok  round  RANDOM #{i + 1} {algo}")
                except Fail as e:
                    fails += 1
                    print(f"FAIL  round  {e}")
        finally:
            g.close()
    s = stats
    print(f"  {s['rounds']} rounds scored ({s['walls']} walls placed, {s['blocked']} blocked runs, "
          f"{s['nopath']} with no path to play), scores from {min(s['scores'], default=0):+d} "
          f"to {max(s['scores'], default=0):+d}")
    return fails, s["rounds"]


def features(mars) -> int:
    """Each check is (name, function); a failure doesn't stop the others."""
    fails = 0
    with tempfile.TemporaryDirectory() as wd:
        g = Game(mars, wd, None)
        try:
            g.wait_baseline()
            g.keys("+" * MAX_SPEED)
            t0, s, goal = g.maze()

            def cursor_border():
                g.keys(move_keys(g.peek("in_cursor")["in_cursor"], 33))
                g.keys("wwaa")
                check(g.peek("in_cursor")["in_cursor"] == 33, "w/a past the top-left border moved the cursor")
                g.keys("S" * 10 + "D" * 10)
                check(g.peek("in_cursor")["in_cursor"] == 30 * 32 + 30, "cursor didn't stop at row/col 30")
                g.keys("W")
                check(g.peek("in_cursor")["in_cursor"] == 26 * 32 + 30, "Shift+W didn't move 4 cells")
                g.keys(move_keys(26 * 32 + 30, 33))

            def off_limits():
                cur = 33
                for c in [s, goal] + [c for c in range(33, 990) if t0[c] == ref.WALL
                                      and 1 <= c // 32 <= 30 and 1 <= c % 32 <= 30][:3]:
                    g.keys(move_keys(cur, c) + "x")
                    cur = c
                t, _, _ = g.maze()
                check(t == t0, "x changed the start, the goal or an original wall")
                check(g.peek("gm_left")["gm_left"] == GAME_WALLS, "a refused wall cost a wall")
                g.keys(move_keys(cur, 33))

            def budget_and_takeback():
                opens = [c for c in range(1024) if t0[c] != ref.WALL and c not in (s, goal)
                         and 1 <= c // 32 <= 30 and 1 <= c % 32 <= 30][:31]
                cur = 33
                for c in opens:
                    g.keys(move_keys(cur, c) + "x")
                    cur = c
                t, _, _ = g.maze()
                check(g.peek("gm_left")["gm_left"] == 0, "walls left isn't 0 after 30 walls")
                check(sum(1 for c in opens if t[c] == ref.WALL) == GAME_WALLS,
                      "not exactly 30 walls placed (the 31st should be refused)")
                check(t[opens[30]] != ref.WALL, "the 31st wall was placed")
                g.keys(move_keys(cur, opens[0]) + "x")
                t, _, _ = g.maze()
                check(t[opens[0]] == t0[opens[0]] and g.peek("gm_left")["gm_left"] == 1,
                      "taking a wall back didn't restore the cell and refund the wall")
                g.keys("c")                      # new round, walls gone
                g.wait_baseline()
                t, _, _ = g.maze()
                check(t == t0 and g.peek("gm_left")["gm_left"] == GAME_WALLS, "c didn't clear the walls")

            def step_reset_pause():
                g.keys("n")
                check(g.peek("srch_expanded")["srch_expanded"] == 1, "n didn't expand exactly one cell")
                g.keys("nn")
                check(g.peek("srch_expanded")["srch_expanded"] == 3, "n n didn't make it 3")
                g.keys("x")                      # a wall at the cursor, then r keeps it
                t_before, _, _ = g.maze()
                g.keys("r")
                t_after, _, _ = g.maze()
                v = g.peek("srch_expanded", "demo_running")
                check(v["srch_expanded"] == 0 and t_after == t_before, "r didn't reset the run or lost a wall")
                g.keys("-" * 10 + " ")           # slowest, start, then pause
                g.cmd("run:2000000")
                g.keys(" ")
                v1 = g.peek("demo_running", "demo_elapsed", "srch_expanded")
                check(v1["demo_running"] == 0, "space didn't pause")
                g.cmd("run:3000000")
                v2 = g.peek("demo_elapsed", "srch_expanded")
                check(v2 == {k: v1[k] for k in v2}, "time or the search moved while paused")
                check(g.peek("demo_speed")["demo_speed"] == 0, "speed went below 1 step per frame")
                g.keys("+" * 10)
                check(g.peek("demo_speed")["demo_speed"] == MAX_SPEED, "speed went past 64 steps per frame")
                g.keys("c")
                g.wait_baseline()

            def keys_during_baseline():
                g.keys("2")                      # new round with DFS: its baseline plays now
                algo_now = g.peek("srch_algo")["srch_algo"]
                if g.peek("demo_gbase")["demo_gbase"] == 1:
                    g.keys("5x")                 # both should be ignored
                    check(g.peek("srch_algo")["srch_algo"] == algo_now, "a key changed the algorithm mid-baseline")
                g.wait_baseline()

            def layouts_cycle():
                seen = []
                for _ in range(8):
                    g.keys("l")
                    g.wait_baseline()
                    seen.append(g.peek("demo_layout")["demo_layout"])
                check(sorted(set(seen)) == list(range(7)) and seen[seen.index(6) + 1] == 0,
                      f"l doesn't cycle 0..6 and wrap: {seen}")
                g.keys("m")
                g.wait_baseline()
                t, s2, g2 = g.maze()
                check(g.peek("demo_layout")["demo_layout"] == 7, "m didn't switch to RANDOM")
                check(all(t[30 * 32 + c] == ref.WALL and t[r * 32 + 30] == ref.WALL
                          for c in range(32) for r in range(32)), "random maze has open cells in row/col 30")
                check(ref.search(t, s2, g2, "bfs").status == "found", "random maze has no path")
                g.keys("l")
                g.wait_baseline()
                check(g.peek("demo_layout")["demo_layout"] == 0, "l after RANDOM didn't go to the first layout")

            def quit_key():
                g.keys("q")
                check(g.exited, "q didn't end the program")

            for name, fn in [("cursor stops at the border; Shift moves 4", cursor_border),
                             ("start, goal and original walls are off limits", off_limits),
                             ("30-wall budget, 31st refused, take-back, c clears", budget_and_takeback),
                             ("n steps one cell; r keeps walls; pause stops time; speed 1..64", step_reset_pause),
                             ("keys are ignored while a baseline plays", keys_during_baseline),
                             ("l cycles and wraps; m makes a solvable random maze", layouts_cycle),
                             ("q quits", quit_key)]:
                try:
                    fn()
                    print(f"  ok  feature  {name}")
                except Fail as e:
                    fails += 1
                    print(f"FAIL  feature  {name}: {e}")
                    if g.exited and name != "q quits":
                        break
        finally:
            g.close()
    return fails


def main() -> int:
    ap = argparse.ArgumentParser(description="Play demo.asm in MARS and check it.")
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--shots")
    ap.add_argument("--mars", default=os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar")))
    a = ap.parse_args()
    if not os.path.exists(a.mars):
        print(f"Can't find MARS at {a.mars}; set MARS_JAR or pass --mars.", file=sys.stderr)
        return 2
    build = os.path.join(ROOT, "harness", "build")
    p = subprocess.run(["javac", "-nowarn", "-cp", a.mars, "-d", build,
                        os.path.join(ROOT, "harness", "DemoDriver.java")], capture_output=True, text=True)
    if p.returncode:
        print(p.stdout + p.stderr, file=sys.stderr)
        return 2
    algos = ["bfs", "astar", "greedy"] if a.quick else ALGOS
    layouts = ["LOOPS", "WEIGHTED", "DP"] if a.quick else LAYOUTS
    if a.shots:
        os.makedirs(a.shots, exist_ok=True)
        a.shots = os.path.abspath(a.shots)
    print(f"Rounds ({len(algos)} algorithms x {len(layouts)} layouts + 2 random mazes, seed {a.seed}):")
    rf, n = rounds(a.mars, algos, layouts, a.seed, a.shots)
    print("Features:")
    ff = features(a.mars)
    print(f"\n{'all passed' if not rf + ff else f'{rf + ff} FAILED'}"
          f" ({n} rounds, 7 feature groups)")
    return 1 if rf + ff else 0


if __name__ == "__main__":
    sys.exit(main())
