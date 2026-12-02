"""Records the gameplay GIFs in docs/gifs/ by playing the game in MARS.

  python3 tools/record_gifs.py            all three
  python3 tools/record_gifs.py high       just one (high, negative, blocked)

Drives harness/DemoDriver.java, grabbing the Bitmap Display after each key and after each game
frame of search progress. Needs MARS ($MARS_JAR or ./Mars4_5.jar), Pillow, and DemoDriver built
into harness/build (its header has the javac line; test_game.py also builds it).
"""
import os
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.join(ROOT, "harness"))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import ref_search as ref  # noqa: E402
from gen_maze import read_bin  # noqa: E402

MARS = os.environ.get("MARS_JAR", os.path.join(ROOT, "Mars4_5.jar"))
OUT = os.path.join(ROOT, "docs", "gifs")
GM_NONE = -2147483648
KEY_MS, RUN_MS, MAP_MS = 130, 60, 450


def rc(r, c):
    return r * 32 + c


# name: (gif file, title, expected (status, score) at the end, actions)
SCENARIOS = {
    "high": ("high_score.gif", "A* on LOOPS: three walls force a long detour", ("found", 359), [
        ("round",),                                   # opening round: A* on LOOPS
        ("goto", rc(16, 9)), ("key", "x"),
        ("goto", rc(26, 29)), ("key", "x"),
        ("goto", rc(27, 25)), ("key", "x"), ("key", "x"),   # place a wall, take it back
        ("goto", rc(27, 26)), ("key", "x"),
        ("key", "-"), ("key", "-"), ("key", "+"), ("key", "+"), ("key", "+"),
        ("run",), ("hold", 2800),
    ]),
    "negative": ("negative_score.gif", "Dijkstra on WEIGHTED: walls that seal off side rooms cut its work",
                 ("found", -261), [
        ("round",),
        ("map", "l"), ("map", "l"), ("map", "l"),     # WIDE, OPEN, WEIGHTED
        ("algo", "3"),                                # Dijkstra
        ("goto", rc(3, 2)), ("key", "x"),
        ("goto", rc(9, 9)), ("key", "x"),
        ("goto", rc(11, 11)), ("key", "x"),
        ("goto", rc(21, 5)), ("key", "x"),
        ("goto", rc(27, 9)), ("key", "x"),
        ("goto", rc(26, 17)), ("key", "x"),
        ("key", "n"), ("key", "n"), ("key", "n"),    # single steps
        ("key", "+"),                                 # 8 steps per frame
        ("run", 8), ("key", " "), ("hold", 700), ("key", " "),    # pause, then resume
        ("finish",), ("hold", 2800),
    ]),
    "blocked": ("blocked.gif", "Greedy on PERFECT: one wall on the only route blocks it", ("nopath", None), [
        ("round",),
        ("algo", "5"),                                # Greedy
        ("map", "l"), ("map", "l"), ("map", "l"), ("map", "l"), ("map", "l"), ("map", "l"),  # ... PERFECT
        ("goto", rc(14, 23)), ("key", "x"),
        ("key", "+"), ("key", "+"), ("key", "+"),
        ("run",), ("hold", 2800),
    ]),
}


class Game:
    def __init__(self, shots):
        cp = MARS + os.pathsep + os.path.join(ROOT, "harness", "build")
        self.shots, self.n, self.frames = shots, 0, []
        self.p = subprocess.Popen(["java", "-Djava.awt.headless=true", "-cp", cp, "DemoDriver",
                                   os.path.join(ROOT, "src", "demo.asm"), shots, "-"], cwd=shots,
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                  text=True, bufsize=1)

    def cmd(self, line):
        self.p.stdin.write(line + "\n")
        self.p.stdin.flush()
        out = []
        while True:
            l = self.p.stdout.readline()
            if not l:
                raise RuntimeError(f"MARS stopped during {line}")
            if l.strip() == "#END":
                return out
            out.append(l.rstrip("\n"))

    def peek(self, *labels):
        vals = {}
        for l in self.cmd("peek:" + ",".join(labels))[1:]:
            if " = " in l:
                k, v = l.strip().split(" = ")
                vals[k] = int(v)
        return vals

    def frame(self, ms):
        name = f"f{self.n:04d}"
        self.cmd(f"shot:{name}")
        self.frames.append((os.path.join(self.shots, name + ".png"), ms))
        self.n += 1

    def key(self, k, ms=KEY_MS):
        self.cmd("k:" + ("_" if k == " " else k))
        self.frame(ms)

    def follow(self, done, ms=RUN_MS, limit=None):
        """Take a GIF frame each time srch_expanded changes, until done(v) or after limit frames."""
        last, frames = None, 0
        for _ in range(20000):
            v = self.peek("srch_expanded", "srch_status", "demo_gbase", "gm_on", "gm_nopath", "gm_last")
            if done(v):
                return
            if v["srch_expanded"] != last:
                last = v["srch_expanded"]
                self.frame(ms)
                frames += 1
                if limit and frames >= limit:
                    return
            self.cmd("run:100000")
        raise RuntimeError("timed out waiting for the search")

    def round(self, ms=RUN_MS):
        self.follow(lambda v: v["demo_gbase"] == 0 and (v["gm_on"] or v["gm_nopath"]), ms)
        self.cmd("run:1500000")                       # the grid's redraw for the player
        self.frame(MAP_MS)

    def close(self):
        try:
            self.cmd("k:q")
        except RuntimeError:
            pass
        self.p.stdin.close()
        self.p.wait(timeout=30)


def check_plan(name):
    """Check with the Python reference that the scenario ends with its expected (status, score)."""
    _, _, (status, score), acts = SCENARIOS[name]
    layouts = ["perfect", "loops", "empty", "open", "weighted", "zero_one", "dp"]
    algos = ["bfs", "dfs", "dijkstra", "astar", "greedy", "01bfs", "dp"]
    layout, algo, cursor, walls = 1, 3, 33, set()  # the demo starts on LOOPS with A*, cursor at (1, 1)
    toggled = []
    for a in acts:
        if a[0] == "map":
            layout, walls = (layout + 1) % 7, set()
        elif a[0] == "algo":
            algo, walls = int(a[1]) - 1, set()
        elif a[0] == "goto":
            cursor = a[1]
        elif a[0] == "key" and a[1] == "x":
            walls ^= {cursor}
            toggled.append(cursor)
    t, s, g = read_bin(os.path.join(ROOT, "src", "mazes", layouts[layout] + ".bin"))
    t = ref.enforce_border(t)
    base = ref.search(t, s, g, algos[algo])
    for c in toggled:
        assert t[c] != ref.WALL and c not in (s, g), f"{name}: cell {divmod(c, 32)} isn't a legal wall"
    for c in walls:
        t[c] = ref.WALL
    r = ref.search(t, s, g, algos[algo])
    got = (r.expanded + 2 * r.steps) - (base.expanded + 2 * base.steps) if r.status == "found" else None
    assert (r.status, got) == (status, score), f"{name}: plan ends {r.status} {got}, expected {status} {score}"


def record(name):
    fname, title, _, acts = SCENARIOS[name]
    check_plan(name)
    with tempfile.TemporaryDirectory() as shots:
        g = Game(shots)
        try:
            for a in acts:
                if a[0] == "round":
                    g.round()
                elif a[0] in ("map", "algo"):
                    g.cmd("k:" + a[1])
                    g.round()
                elif a[0] == "goto":
                    cur = g.peek("in_cursor")["in_cursor"]
                    dr, dc = a[1] // 32 - cur // 32, a[1] % 32 - cur % 32
                    keys = ""
                    for d, big, small in ((dr, "S", "s"), (-dr, "W", "w"), (dc, "D", "d"), (-dc, "A", "a")):
                        if d > 0:
                            keys += big * (d // 4) + small * (d % 4)
                    for k in keys:
                        g.key(k, 90)
                elif a[0] == "key":
                    g.key(a[1])
                elif a[0] == "run":
                    g.key(" ", RUN_MS)
                    lim = a[1] if len(a) > 1 else None
                    g.follow(lambda v: v["srch_status"] != 0 and v["gm_last"] != GM_NONE, limit=lim)
                    if not lim:
                        g.cmd("run:400000")
                        g.frame(RUN_MS)
                elif a[0] == "finish":
                    g.follow(lambda v: v["srch_status"] != 0 and v["gm_last"] != GM_NONE)
                    g.cmd("run:400000")
                    g.frame(RUN_MS)
                elif a[0] == "hold":
                    path, ms = g.frames[-1]
                    g.frames[-1] = (path, ms + a[1])
            frames = [(Image.open(p).convert("RGB"), ms) for p, ms in g.frames]
        finally:
            g.close()
    # one palette for every frame (the game uses a few dozen colors), no dithering
    colors = set()
    for im, _ in frames:
        colors.update(c for _, c in im.getcolors(1 << 16))
    pal_img = Image.new("P", (1, 1))
    pal = [v for c in sorted(colors) for v in c]
    pal_img.putpalette(pal + [0] * (768 - len(pal)))
    seq = [im.quantize(palette=pal_img, dither=Image.Dither.NONE) for im, _ in frames]
    os.makedirs(OUT, exist_ok=True)
    out = os.path.join(OUT, fname)
    seq[0].save(out, save_all=True, append_images=seq[1:], duration=[ms for _, ms in frames], loop=0,
                optimize=False, disposal=1)
    total = sum(ms for _, ms in frames) / 1000
    print(f"wrote docs/gifs/{fname}: {len(seq)} frames, {total:.1f} s, {os.path.getsize(out) // 1024} KB  ({title})")


def main():
    names = sys.argv[1:] or list(SCENARIOS)
    for n in names:
        record(n)


if __name__ == "__main__":
    main()
