# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# consts.asm: shared constants. Only .eqv lines, so it emits nothing.
# Include it first in every entry file (before the build_*.asm macros).
#
# MARS does plain text substitution for .eqv and can't evaluate arithmetic
# like COLS*4, so every value here is a literal.

# ---- grid ----------------------------------------------------------------
.eqv COLS		32		# cells per row; cell i = r*32 + c
.eqv NCELLS		1024		# 32 x 32
.eqv WALL		-1		# terrain value of a wall (weights are 0..9)
.eqv INF		0x3FFFFFFF	# "not reached yet" in gscore; INF + 9 can't overflow
.eqv MAZE_BYTES		4104		# terrain (1024 words) + start + goal
.eqv RING_MASK		4095		# queue / deque ring buffers hold 4096 entries

# ---- search status (search_step / dp_step return value) --------------------
.eqv ST_RUNNING		0
.eqv ST_FOUND		1
.eqv ST_NOPATH		2

# ---- algorithm ids (index into algo_table in search.asm) --------------------
.eqv A_BFS		0
.eqv A_DFS		1
.eqv A_DIJKSTRA		2
.eqv A_ASTAR		3
.eqv A_GREEDY		4
.eqv A_ZBFS		5		# 0-1 BFS
.eqv A_DP		6
.eqv NALGOS		7

# ---- algo_table row layout: 16 words (64 bytes) per algorithm --------------
.eqv D_RUNINIT		0		# search_init or dp_init
.eqv D_RUNSTEP		4		# search_step or dp_step
.eqv D_FRINIT		8		# frontier: reset
.eqv D_PUSH		12		# frontier: push(a0 cell, a1 priority, a2 step cost)
.eqv D_POP		16		# frontier: pop() -> v0 cell, or -1 if empty
.eqv D_CMASK		20		# step cost = (terrain & CMASK) + CADD
.eqv D_CADD		24
.eqv D_GMASK		28		# priority  = (g & GMASK) + heuristic
.eqv D_HFLAG		32		# 0 none, 1 Manhattan, 2 Manhattan if admissible
.eqv D_ALWAYS		36		# 1 = push a seen cell again even if g didn't improve
.eqv D_NAME		40		# display name (asciiz)
.eqv D_ARG		44		# command-line name (asciiz)

# ---- colors (0x00RRGGBB), from the Quant Guild reference palette ------------
# Display: 512x512 pixels (Bitmap Display: unit 1x1, 512 x 512, base 0x10010000).
# The grid is the top-left 352x352: 32 cells of 11 pixels (10 painted + a black
# line). The panel is the 160-pixel column on the right (names, complexity,
# live run, game) and the 160-pixel strip along the bottom (the baseline run's
# mini map, the controls and the color key). See stats.asm for the layout.
.eqv DISP_BYTES		0x100000	# 512 * 512 pixels * 4 bytes (imageBuffer's size)
.eqv GRID_PX		352		# grid width and height in pixels
.eqv CELL_PX		11		# one cell: 10 painted pixels + a black line
.eqv GRID_VIS		341		# pixels actually drawn: rows and columns 0..30. Row and
					# column 31 (the outer wall ring) are never drawn: mazes
					# are carved on odd cells 1..29, so row and column 30 are
					# always wall already, and drawing 31 too gave the bottom
					# and right a double border. Pixels 341..351 are panel.
.eqv CELL_ROW_BYTES	22528		# one row of cells: 11 pixel rows * 2048 bytes
.eqv CELL_COL_BYTES	44		# one column of cells: 11 pixels * 4 bytes
.eqv PANEL_W		160		# right column width = bottom strip height (512 - 352)
.eqv MINI_X		358		# mini map: 96x96 (3 pixels per cell), bottom of the right column
.eqv MINI_Y		410
.eqv MINI_BASE		0xCD598		# its top-left (358, 410): 410*2048 + 358*4

.eqv COL_WALL		0x000C0F17
.eqv COL_PATH		0x00F5C542
.eqv COL_START		0x003FC960
.eqv COL_GOAL		0x00E94E5C
.eqv COL_CURSOR		0x00FF4FD8
.eqv COL_MYWALL		0x00A8432F		# walls the player added in a game round (brick red)
.eqv COL_PANEL		0x00181F2E		# side panel background
.eqv COL_TEXT		0x00DFE6F3		# panel text
.eqv COL_DIM		0x008C98B2		# panel labels
.eqv COL_ACCENT		0x00F5C542		# names and scores
.eqv COL_GOOD		0x003FC960		# "ON"

# ---- demo actions: in_dispatch returns one, demo.asm carries it out ---------
.eqv ACT_NONE		0
.eqv ACT_RUN		1		# run / pause
.eqv ACT_STEP		2		# one step
.eqv ACT_RESET		3		# restart the search, keep the maze and walls
.eqv ACT_ALGO		4		# v1 = algorithm id: new round with it
.eqv ACT_FASTER		5
.eqv ACT_SLOWER		6
.eqv ACT_WALL		7		# the player added or took back a wall
.eqv ACT_NEXTMAZE	8		# new round on the next built-in layout
.eqv ACT_RANDMAZE	9		# new round on a random maze
.eqv ACT_CLEARWALLS	10		# new round on the same maze (player's walls gone)
.eqv ACT_QUIT		11

# ---- stump-the-search game ----------------------------------------------------
.eqv GAME_WALLS		30		# walls a player may add per round
.eqv GAME_STEP_PTS	2		# a run's work = cells expanded + this per path step
					# (also spelled out on the panel's rules line)
.eqv GM_NONE		0x80000000	# gm_last: no run scored yet this round
.eqv GM_BLOCKED		0x80000001	# gm_last: the last run found no path

# ---- MMIO (Keyboard and Display MMIO Simulator) -----------------------------
# Base 0xFFFF0000: +0 receiver control, +4 receiver data,
#                  +8 transmitter control, +12 transmitter data.
.eqv MMIO_HI		0xFFFF		# lui $reg, MMIO_HI  ->  $reg = 0xFFFF0000
