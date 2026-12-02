# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# stats.asm: the panel: what the algorithm is and what it costs (complexity
# and the live work bound), the live run's numbers, the game's numbers, the
# color key, the round's baseline run, and the controls, drawn as pixel text
# on the Bitmap Display. Demo build only.
# Module rules: prefix every label with st_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Why the bitmap and not the MMIO text window: MARS's MMIO display edits its
# text box from the simulator thread one character at a time, which can stall
# or hang MARS, and Assemble clears its ready bit so it can sit there blank.
# The keyboard half of that tool is still how keys come in.
#
# Layout (render.asm draws the grid, the panel background and the mini map).
# Text is a 5x7 font, 6 pixels per character; "2x" text doubles every pixel
# (12 pixels per character, 14 tall). Rows are 11 pixels apart.
#   right column, x 358..508 (25 characters):
#     y   4  algorithm name (2x), then its full name and the maze
#     y  47  COMPLEXITY (values at x 412): time, space, frontier, optimal, V/E/H, the work
#            bound's formula, its value for this maze, and the work so far
#     y 152  LIVE RUN: status, expanded, frontier, peak, steps, cost, time, speed
#     y 257  GAME: score (2x: your work minus the baseline's), your work,
#            base work, walls left, high score, round
#     y 345  COLOR KEY (two columns)
#     y 410  the round's baseline run: mini map at x 358, its numbers at x 458
#   bottom strip, x 4..346, y 357..: the game in two lines, then the controls
#
# The work bound: the search counts every frontier pop, every move it looks
# at and every heap sift (srch_pops, srch_scans, srch_sifts), and srch_graph
# counts the maze's open cells V and moves E. The total can never exceed the
# bound shown (V+E for BFS, 2E+1 for DFS and 0-1 BFS, 2E+1+2(E+1)H for the
# heap searches, R for the DP sweep); harness/compare.py checks that on every
# maze. Big-O is that bound with the constants dropped.
#
# Each field remembers the value it last drew (st_last); st_draw only redraws
# fields that changed, since every pixel store makes the display repaint.

.eqv ST_X	358		# right column: labels
.eqv ST_VX	412		# right column: text values (16 characters)
.eqv ST_NX	472		# right column: numbers, 6 characters right-aligned
.eqv ST_CX	4		# bottom strip: first column
.eqv ST_CX2	178		# bottom strip: second column of keys
.eqv ST_PX	458		# baseline run caption, beside the mini map
.eqv ST_UNKNOWN	0x7FFFFFFF	# an st_last value that matches nothing: redraw
.eqv ST_NFIELDS	24
.eqv COL_RULE	0x002C3650	# section rules
.eqv COL_BAD	0x00E94E5C	# "NO" and NO PATH

	.data
	.align 2
st_last:	.space 96		# ST_NFIELDS words
st_num:		.space 12		# number-to-text scratch
st_big:		.space 12		# 2x score text
# ---- static text --------------------------------------------------------
st_l_maze:	.asciiz "MAZE"
st_h_cx:	.asciiz "COMPLEXITY"
st_l_time:	.asciiz "TIME"
st_l_space:	.asciiz "SPACE"
st_l_front:	.asciiz "FRONTIER"
st_l_opt:	.asciiz "OPTIMAL"
st_l_v:		.asciiz "V"
st_l_e:		.asciiz "E"
st_l_h:		.asciiz "H"
st_l_r:		.asciiz "R"
st_l_bound:	.asciiz "BOUND"
st_l_max:	.asciiz "MAX OPS"
st_l_used:	.asciiz "OPS USED"
st_pct:		.asciiz "%"
st_h_live:	.asciiz "LIVE RUN"
st_l_status:	.asciiz "STATUS"
st_l_exp:	.asciiz "EXPANDED"
st_l_peak:	.asciiz "PEAK FRONTIER"
st_l_steps:	.asciiz "PATH STEPS"
st_l_cost:	.asciiz "PATH COST"
st_l_ms:	.asciiz "TIME (MS)"
st_l_speed:	.asciiz "STEPS/FRAME"
st_h_game:	.asciiz "GAME"
st_l_score:	.asciiz "SCORE"
st_l_base:	.asciiz "BASE WORK"
st_l_work:	.asciiz "YOUR WORK"
st_l_left:	.asciiz "WALLS LEFT"
st_l_high:	.asciiz "HIGH SCORE"
st_l_round:	.asciiz "ROUND"
st_h_key:	.asciiz "COLOR KEY"
st_lg0:		.asciiz "START"
st_lg1:		.asciiz "GOAL"
st_lg2:		.asciiz "WALL"
st_lg3:		.asciiz "YOUR WALL"
st_lg4:		.asciiz "FRONTIER"
st_lg5:		.asciiz "EXPANDED"
st_lg6:		.asciiz "PATH"
st_lg7:		.asciiz "COSTLY"
st_l_pin:	.asciiz "BASELINE"
st_l_pexp:	.asciiz "EXPANDED"
st_l_psteps:	.asciiz "STEPS"
st_l_pscore:	.asciiz "WORK"
# bottom strip
st_c_title:	.asciiz "STUMP THE SEARCH"
st_c_k0:	.asciiz "WASD"
st_c_d0:	.asciiz "MOVE (SHIFT: 4)"
st_c_k1:	.asciiz "X"
st_c_d1:	.asciiz "ADD/REMOVE WALL"
st_c_k2:	.asciiz "C"
st_c_d2:	.asciiz "CLEAR MY WALLS"
st_c_k3:	.asciiz "+ -"
st_c_d3:	.asciiz "SPEED"
st_c_k4:	.asciiz "SPACE"
st_c_d4:	.asciiz "RUN + SCORE"
st_c_k5:	.asciiz "N"
st_c_d5:	.asciiz "ONE STEP"
st_c_k6:	.asciiz "R"
st_c_d6:	.asciiz "RESET THE RUN"
st_c_k7:	.asciiz "Q"
st_c_d7:	.asciiz "QUIT"
st_c_nr:	.asciiz "NEW ROUND:"
st_c_k8:	.asciiz "L"
st_c_d8:	.asciiz "NEXT MAZE"
st_c_k9:	.asciiz "M"
st_c_d9:	.asciiz "RANDOM MAZE"
st_c_algos:	.asciiz "1 BFS  2 DFS  3 DIJKSTRA  4 A*  5 GREEDY"
st_c_algos2:	.asciiz "6 0-1 BFS  7 DP SWEEP"
# the two lines under the title: playing, or no path to play (57 characters,
# padded so each covers the other)
st_m_p0:	.asciiz "ADD WALLS SO THE SEARCH WORKS HARDER. KEEP THE GOAL OPEN."
st_m_p1:	.asciiz "SCORE = YOUR WORK - BASE WORK. WORK = EXPANDED + 2xSTEPS "
st_m_n0:	.asciiz "NO PATH: THIS ALGORITHM CANNOT REACH THE GOAL HERE.      "
st_m_n1:	.asciiz "PICK ANOTHER ALGORITHM (1-7) OR MAZE (L, M).             "
# ---- values ---------------------------------------------------------------
st_r0:		.asciiz "PLAYING"
st_r1:		.asciiz "BASELINE"
st_r2:		.asciiz "NO PATH"
st_r3:		.asciiz "-"
st_s0:		.asciiz "READY"
st_s1:		.asciiz "RUNNING"
st_s2:		.asciiz "PAUSED"
st_s3:		.asciiz "FOUND"
st_s4:		.asciiz "NO PATH"
st_none:	.asciiz "-"
st_blank16:	.asciiz "                "
st_blank8:	.asciiz "        "
st_blank6:	.asciiz "      "
st_blank12:	.asciiz "            "	# 2x: the whole name row
st_blank25:	.asciiz "                         "
# per algorithm (BFS, DFS, Dijkstra, A*, Greedy, 0-1 BFS, DP sweep)
st_fn0:	.asciiz "BREADTH-FIRST SEARCH"
st_fn1:	.asciiz "DEPTH-FIRST SEARCH"
st_fn2:	.asciiz "CHEAPEST PATH, MIN-HEAP"
st_fn3:	.asciiz "DIJKSTRA + MANHATTAN H"
st_fn4:	.asciiz "GREEDY BEST-FIRST ON H"
st_fn5:	.asciiz "BFS ON A DEQUE, 0/1 COSTS"
st_fn6:	.asciiz "DYNAMIC PROGRAMMING SWEEP"
st_ti0:	.asciiz "O(V+E)"
st_ti1:	.asciiz "O(E LOG V)"
st_ti2:	.asciiz "O(R), R = RECT"
st_sp0:	.asciiz "O(V)"
st_sp1:	.asciiz "O(E)"
st_fr0:	.asciiz "QUEUE (FIFO)"
st_fr1:	.asciiz "STACK (LIFO)"
st_fr2:	.asciiz "MIN-HEAP ON G"
st_fr3:	.asciiz "MIN-HEAP ON G+H"
st_fr4:	.asciiz "MIN-HEAP ON H"
st_fr5:	.asciiz "DEQUE (0-1)"
st_fr6:	.asciiz "NONE: ROW SWEEP"
st_op0:	.asciiz "YES (FEWEST)"
st_op1:	.asciiz "NO"
st_op2:	.asciiz "YES (CHEAPEST)"
st_op3:	.asciiz "YES (RIGHT/DOWN)"
st_bd0:	.asciiz "V + E"
st_bd1:	.asciiz "2E + 1"
st_bd2:	.asciiz "2E+1+2(E+1)H"
st_bd3:	.asciiz "R"
	.align 2
# one row per algorithm: full name, time, space, frontier, optimal,
# optimal's color, bound formula, bound kind (0 V+E, 1 2E+1, 2 heap, 3 R)
st_algo_tab:
	.word st_fn0, st_ti0, st_sp0, st_fr0, st_op0, COL_GOOD, st_bd0, 0
	.word st_fn1, st_ti0, st_sp1, st_fr1, st_op1, COL_BAD,  st_bd1, 1
	.word st_fn2, st_ti1, st_sp1, st_fr2, st_op2, COL_GOOD, st_bd2, 2
	.word st_fn3, st_ti1, st_sp1, st_fr3, st_op2, COL_GOOD, st_bd2, 2
	.word st_fn4, st_ti1, st_sp1, st_fr4, st_op1, COL_BAD,  st_bd2, 2
	.word st_fn5, st_ti0, st_sp1, st_fr5, st_op2, COL_GOOD, st_bd1, 1
	.word st_fn6, st_ti2, st_sp0, st_fr6, st_op3, COL_GOOD, st_bd3, 3
st_status_tab:	.word st_s0, st_s1, st_s2, st_s3, st_s4
st_status_col:	.word COL_TEXT, COL_ACCENT, COL_TEXT, COL_GOOD, COL_BAD
st_round_tab:	.word st_r0, st_r1, st_r2, st_r3
st_round_col:	.word COL_GOOD, COL_ACCENT, COL_BAD, COL_DIM
# static text: (string, x, y, color), 0-terminated
st_static:
	.word st_l_maze, ST_X, 33, COL_DIM
	.word st_h_cx, ST_X, 47, COL_ACCENT
	.word st_l_time, ST_X, 60, COL_DIM
	.word st_l_space, ST_X, 71, COL_DIM
	.word st_l_front, ST_X, 82, COL_DIM
	.word st_l_opt, ST_X, 93, COL_DIM
	.word st_l_v, ST_X, 104, COL_DIM
	.word st_l_e, 406, 104, COL_DIM
	.word st_l_bound, ST_X, 115, COL_DIM
	.word st_l_max, ST_X, 126, COL_DIM
	.word st_l_used, ST_X, 137, COL_DIM
	.word st_pct, 502, 137, COL_DIM
	.word st_h_live, ST_X, 152, COL_ACCENT
	.word st_l_status, ST_X, 165, COL_DIM
	.word st_l_exp, ST_X, 176, COL_DIM
	.word st_l_front, ST_X, 187, COL_DIM
	.word st_l_peak, ST_X, 198, COL_DIM
	.word st_l_steps, ST_X, 209, COL_DIM
	.word st_l_cost, ST_X, 220, COL_DIM
	.word st_l_ms, ST_X, 231, COL_DIM
	.word st_l_speed, ST_X, 242, COL_DIM
	.word st_h_game, ST_X, 257, COL_ACCENT
	.word st_l_score, ST_X, 274, COL_DIM
	.word st_l_work, ST_X, 288, COL_DIM
	.word st_l_base, ST_X, 299, COL_DIM
	.word st_l_left, ST_X, 310, COL_DIM
	.word st_l_high, ST_X, 321, COL_DIM
	.word st_l_round, ST_X, 332, COL_DIM
	.word st_h_key, ST_X, 345, COL_ACCENT
	.word st_lg0, 368, 358, COL_TEXT
	.word st_lg1, 444, 358, COL_TEXT
	.word st_lg2, 368, 369, COL_TEXT
	.word st_lg3, 444, 369, COL_TEXT
	.word st_lg4, 368, 380, COL_TEXT
	.word st_lg5, 444, 380, COL_TEXT
	.word st_lg6, 368, 391, COL_TEXT
	.word st_lg7, 444, 391, COL_TEXT
	.word st_l_pin, ST_PX, 410, COL_ACCENT
	.word st_c_k0, ST_CX, 404, COL_ACCENT
	.word st_c_d0, 40, 404, COL_TEXT
	.word st_c_k1, ST_CX, 415, COL_ACCENT
	.word st_c_d1, 40, 415, COL_TEXT
	.word st_c_k2, ST_CX, 426, COL_ACCENT
	.word st_c_d2, 40, 426, COL_TEXT
	.word st_c_k3, ST_CX, 437, COL_ACCENT
	.word st_c_d3, 40, 437, COL_TEXT
	.word st_c_k4, ST_CX2, 404, COL_ACCENT
	.word st_c_d4, 214, 404, COL_TEXT
	.word st_c_k5, ST_CX2, 415, COL_ACCENT
	.word st_c_d5, 214, 415, COL_TEXT
	.word st_c_k6, ST_CX2, 426, COL_ACCENT
	.word st_c_d6, 214, 426, COL_TEXT
	.word st_c_k7, ST_CX2, 437, COL_ACCENT
	.word st_c_d7, 214, 437, COL_TEXT
	.word st_c_nr, ST_CX, 455, COL_DIM
	.word st_c_k8, 70, 455, COL_ACCENT
	.word st_c_d8, 82, 455, COL_TEXT
	.word st_c_k9, 154, 455, COL_ACCENT
	.word st_c_d9, 166, 455, COL_TEXT
	.word st_c_algos, ST_CX, 468, COL_TEXT
	.word st_c_algos2, ST_CX, 479, COL_TEXT
	.word 0
# section rules: (x, y, width), 0-terminated
st_rules:
	.word ST_X, 56, 150
	.word ST_X, 161, 150
	.word ST_X, 266, 150
	.word ST_X, 354, 150
	.word ST_CX, 397, 342
	.word 0
# color key swatches: (x, y, color), 0-terminated
st_swatches:
	.word ST_X, 358, COL_START
	.word 434, 358, COL_GOAL
	.word ST_X, 369, COL_WALL
	.word 434, 369, COL_MYWALL
	.word ST_X, 380, 0x002ECCA4
	.word 434, 380, 0x005665B0
	.word ST_X, 391, COL_PATH
	.word 434, 391, 0x00795F49
	.word 0
# 5x7 font for ASCII 32..90 (space .. Z), 8 bytes per glyph: rows top to
# bottom, bit 4 = leftmost pixel, 8th byte unused. Lowercase is drawn as
# uppercase; anything else outside the range draws as a space.
st_font:
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# ' '
	.byte 4, 4, 4, 4, 4, 0, 4, 0	# '!'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '"'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '#'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '$'
	.byte 24, 25, 2, 4, 8, 19, 3, 0	# '%'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '&'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) "'"
	.byte 2, 4, 8, 8, 8, 4, 2, 0	# '('
	.byte 8, 4, 2, 2, 2, 4, 8, 0	# ')'
	.byte 0, 4, 21, 14, 21, 4, 0, 0	# '*'
	.byte 0, 4, 4, 31, 4, 4, 0, 0	# '+'
	.byte 0, 0, 0, 0, 12, 4, 8, 0	# ','
	.byte 0, 0, 0, 31, 0, 0, 0, 0	# '-'
	.byte 0, 0, 0, 0, 0, 12, 12, 0	# '.'
	.byte 0, 1, 2, 4, 8, 16, 0, 0	# '/'
	.byte 14, 17, 19, 21, 25, 17, 14, 0	# '0'
	.byte 4, 12, 4, 4, 4, 4, 14, 0	# '1'
	.byte 14, 17, 1, 2, 4, 8, 31, 0	# '2'
	.byte 31, 2, 4, 2, 1, 17, 14, 0	# '3'
	.byte 2, 6, 10, 18, 31, 2, 2, 0	# '4'
	.byte 31, 16, 30, 1, 1, 17, 14, 0	# '5'
	.byte 6, 8, 16, 30, 17, 17, 14, 0	# '6'
	.byte 31, 1, 2, 4, 8, 8, 8, 0	# '7'
	.byte 14, 17, 17, 14, 17, 17, 14, 0	# '8'
	.byte 14, 17, 17, 15, 1, 2, 12, 0	# '9'
	.byte 0, 12, 12, 0, 12, 12, 0, 0	# ':'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) ';'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '<'
	.byte 0, 0, 31, 0, 31, 0, 0, 0	# '='
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '>'
	.byte 14, 17, 1, 2, 4, 0, 4, 0	# '?'
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '@'
	.byte 14, 17, 17, 31, 17, 17, 17, 0	# 'A'
	.byte 30, 17, 17, 30, 17, 17, 30, 0	# 'B'
	.byte 14, 17, 16, 16, 16, 17, 14, 0	# 'C'
	.byte 28, 18, 17, 17, 17, 18, 28, 0	# 'D'
	.byte 31, 16, 16, 30, 16, 16, 31, 0	# 'E'
	.byte 31, 16, 16, 30, 16, 16, 16, 0	# 'F'
	.byte 14, 17, 16, 23, 17, 17, 15, 0	# 'G'
	.byte 17, 17, 17, 31, 17, 17, 17, 0	# 'H'
	.byte 14, 4, 4, 4, 4, 4, 14, 0	# 'I'
	.byte 7, 2, 2, 2, 2, 18, 12, 0	# 'J'
	.byte 17, 18, 20, 24, 20, 18, 17, 0	# 'K'
	.byte 16, 16, 16, 16, 16, 16, 31, 0	# 'L'
	.byte 17, 27, 21, 21, 17, 17, 17, 0	# 'M'
	.byte 17, 17, 25, 21, 19, 17, 17, 0	# 'N'
	.byte 14, 17, 17, 17, 17, 17, 14, 0	# 'O'
	.byte 30, 17, 17, 30, 16, 16, 16, 0	# 'P'
	.byte 14, 17, 17, 17, 21, 18, 13, 0	# 'Q'
	.byte 30, 17, 17, 30, 20, 18, 17, 0	# 'R'
	.byte 15, 16, 16, 14, 1, 1, 30, 0	# 'S'
	.byte 31, 4, 4, 4, 4, 4, 4, 0	# 'T'
	.byte 17, 17, 17, 17, 17, 17, 14, 0	# 'U'
	.byte 17, 17, 17, 17, 17, 10, 4, 0	# 'V'
	.byte 17, 17, 17, 21, 21, 21, 10, 0	# 'W'
	.byte 17, 17, 10, 4, 10, 17, 17, 0	# 'X'
	.byte 17, 17, 10, 4, 4, 4, 4, 0	# 'Y'
	.byte 31, 1, 2, 4, 8, 16, 31, 0	# 'Z'
	.align 2
	.text

# ST_GLYPH: t0 = a character -> t2 = address of its 7 font rows. A macro, not
# a routine, so st_text and st_text2 stay leaves (a jal would overwrite their
# $ra). Lowercase is drawn as uppercase; anything outside ' '..'Z' as a space.
# Clobbers $t0, $t1, $t2.
.macro ST_GLYPH
	addiu	$t1, $t0, -97		# lowercase -> uppercase
	sltiu	$t1, $t1, 26
	beqz	$t1, st_g_upper
	addiu	$t0, $t0, -32
st_g_upper:
	addiu	$t0, $t0, -32		# glyph index: ' ' = 0 ... 'Z' = 58
	sltiu	$t1, $t0, 59
	bnez	$t1, st_g_known
	li	$t0, 0			# no glyph: a space
st_g_known:
	sll	$t0, $t0, 3		# 8 bytes per glyph
	la	$t2, st_font
	addu	$t2, $t2, $t0
.end_macro

# st_text(a0 = x, a1 = y, a2 = string, a3 = color): draw text at pixel (x, y),
# 6 pixels per character, background included so it overwrites old text.
# Leaf. Clobbers $t0-$t9 and $a2.
st_text:
	la	$t9, imageBuffer
	sll	$t0, $a1, 11		# y * 2048 bytes per pixel row
	addu	$t9, $t9, $t0
	sll	$t0, $a0, 2		# x * 4
	addu	$t9, $t9, $t0		# t9 = top-left pixel of the next character
	li	$t8, COL_PANEL
st_t_char:
	lbu	$t0, 0($a2)
	beqz	$t0, st_t_done
	ST_GLYPH			# t2 = this character's 7 rows
	move	$t3, $t9
	li	$t4, 7			# 7 pixel rows
st_t_row:
	lbu	$t5, 0($t2)		# this row's bits, bit 4 = leftmost
	li	$t6, 16
	move	$t7, $t3
st_t_col:
	and	$t1, $t5, $t6
	beqz	$t1, st_t_bg
	sw	$a3, 0($t7)
	j	st_t_next
st_t_bg:
	sw	$t8, 0($t7)
st_t_next:
	addiu	$t7, $t7, 4
	srl	$t6, $t6, 1
	bnez	$t6, st_t_col
	sw	$t8, 0($t7)		# 6th column: gap between characters
	addiu	$t3, $t3, 2048
	addiu	$t2, $t2, 1
	addiu	$t4, $t4, -1
	bnez	$t4, st_t_row
	addiu	$t9, $t9, 24		# next character, 6 pixels right
	addiu	$a2, $a2, 1
	j	st_t_char
st_t_done:
	jr	$ra

# st_text2(a0 = x, a1 = y, a2 = string, a3 = color): the same at double size:
# every font pixel is a 2x2 block, 12 pixels per character, 14 rows.
# Leaf. Clobbers $t0-$t9 and $a2.
st_text2:
	la	$t9, imageBuffer
	sll	$t0, $a1, 11
	addu	$t9, $t9, $t0
	sll	$t0, $a0, 2
	addu	$t9, $t9, $t0
	li	$t8, COL_PANEL
st_t2_char:
	lbu	$t0, 0($a2)
	beqz	$t0, st_t2_done
	ST_GLYPH
	move	$t3, $t9
	li	$t4, 7
st_t2_row:
	lbu	$t5, 0($t2)
	li	$t6, 32			# 6 columns: bits 4..0, then the gap (bit -1)
	move	$t7, $t3
st_t2_col:
	srl	$t6, $t6, 1
	move	$t0, $t8		# background, unless this font bit is set
	and	$t1, $t5, $t6
	beqz	$t1, st_t2_put
	move	$t0, $a3
st_t2_put:
	sw	$t0, 0($t7)		# the 2x2 block
	sw	$t0, 4($t7)
	sw	$t0, 2048($t7)
	sw	$t0, 2052($t7)
	addiu	$t7, $t7, 8
	bnez	$t6, st_t2_col		# the gap column has t6 = 0: last one
	addiu	$t3, $t3, 4096		# two pixel rows down
	addiu	$t2, $t2, 1
	addiu	$t4, $t4, -1
	bnez	$t4, st_t2_row
	addiu	$t9, $t9, 48		# next character, 12 pixels right
	addiu	$a2, $a2, 1
	j	st_t2_char
st_t2_done:
	jr	$ra


# st_itoa6(a0 = value >= 0) -> v0 = 6-char right-aligned string in st_num. Leaf.
st_itoa6:
	la	$t0, st_num
	li	$t1, 32
	sb	$t1, 0($t0)
	sb	$t1, 1($t0)
	sb	$t1, 2($t0)
	sb	$t1, 3($t0)
	sb	$t1, 4($t0)
	sb	$zero, 6($t0)
	addiu	$t2, $t0, 5
	li	$t3, 10
st_it_loop:
	divu	$a0, $t3
	mfhi	$t4
	mflo	$a0
	addiu	$t4, $t4, 48
	sb	$t4, 0($t2)
	addiu	$t2, $t2, -1
	beqz	$a0, st_it_done
	bge	$t2, $t0, st_it_loop
st_it_done:
	move	$v0, $t0
	jr	$ra

# st_num6(a0 = x, a1 = y, a2 = value 0..999999, a3 = color): 6 characters,
# right-aligned.
st_num6:
	addiu	$sp, $sp, -12
	sw	$ra, 8($sp)
	sw	$a0, 4($sp)
	sw	$a1, 0($sp)
	move	$a0, $a2
	jal	st_itoa6
	move	$a2, $v0
	lw	$a1, 0($sp)
	lw	$a0, 4($sp)
	jal	st_text
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
	jr	$ra

# st_num4(a0 = x, a1 = y, a2 = value 0..9999, a3 = color): 4 characters,
# right-aligned.
st_num4:
	addiu	$sp, $sp, -12
	sw	$ra, 8($sp)
	sw	$a0, 4($sp)
	sw	$a1, 0($sp)
	move	$a0, $a2
	jal	st_itoa6
	addiu	$a2, $v0, 2		# the last 4 of its 6 characters
	lw	$a1, 0($sp)
	lw	$a0, 4($sp)
	jal	st_text
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
	jr	$ra

# st_swatch(a0 = x, a1 = y, a2 = color): a 7x7 key square: a 1-pixel
# outline in COL_DIM (so dark colors like walls still show on the panel) with
# the color inside. Leaf.
st_swatch:
	la	$t0, imageBuffer
	sll	$t1, $a1, 11
	addu	$t0, $t0, $t1
	sll	$t1, $a0, 2
	addu	$t0, $t0, $t1		# top-left pixel
	li	$t3, COL_DIM
	li	$t2, 7
st_sw_row:
	move	$t4, $a2		# inside rows: outline, color, outline
	li	$t1, 7
	beq	$t2, $t1, st_sw_edge	# top row
	li	$t1, 1
	bne	$t2, $t1, st_sw_draw
st_sw_edge:
	move	$t4, $t3		# top and bottom rows: all outline
st_sw_draw:
	sw	$t3, 0($t0)
	sw	$t4, 4($t0)
	sw	$t4, 8($t0)
	sw	$t4, 12($t0)
	sw	$t4, 16($t0)
	sw	$t4, 20($t0)
	sw	$t3, 24($t0)
	addiu	$t0, $t0, 2048
	addiu	$t2, $t2, -1
	bnez	$t2, st_sw_row
	jr	$ra

# st_value(a1 = y, a2 = string of up to 16 characters, a3 = color): a text
# value in the right column (x 412): blank the old one, then draw this one.
st_value:
	addiu	$sp, $sp, -12
	sw	$ra, 8($sp)
	sw	$a2, 4($sp)
	sw	$a1, 0($sp)
	li	$a0, ST_VX
	la	$a2, st_blank16
	jal	st_text
	li	$a0, ST_VX
	lw	$a1, 0($sp)
	lw	$a2, 4($sp)
	jal	st_text
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
	jr	$ra

# st_full(): draw all static text, rules and swatches, then every field.
# Called once at startup (render.asm has already filled the panel background).
st_full:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	la	$s0, st_static
st_f_text:
	lw	$a2, 0($s0)
	beqz	$a2, st_f_rules
	lw	$a0, 4($s0)
	lw	$a1, 8($s0)
	lw	$a3, 12($s0)
	jal	st_text
	addiu	$s0, $s0, 16
	j	st_f_text
st_f_rules:
	la	$s0, st_rules
st_f_rl:
	lw	$a0, 0($s0)
	beqz	$a0, st_f_sw
	lw	$a1, 4($s0)
	lw	$a2, 8($s0)
	li	$a3, 1
	li	$t9, COL_RULE
	jal	rend_fill_rect
	addiu	$s0, $s0, 12
	j	st_f_rl
st_f_sw:
	la	$s0, st_swatches
st_f_swl:
	lw	$a0, 0($s0)
	beqz	$a0, st_f_title
	lw	$a1, 4($s0)
	lw	$a2, 8($s0)
	jal	st_swatch
	addiu	$s0, $s0, 12
	j	st_f_swl
st_f_title:
	li	$a0, ST_CX		# the game's name, 2x, over the controls
	li	$a1, 357
	la	$a2, st_c_title
	li	$a3, COL_ACCENT
	jal	st_text2
	li	$t0, ST_UNKNOWN		# forget what was drawn: draw every field
	la	$t1, st_last
	li	$t2, ST_NFIELDS
st_f_forget:
	sw	$t0, 0($t1)
	addiu	$t1, $t1, 4
	addiu	$t2, $t2, -1
	bnez	$t2, st_f_forget
	jal	st_draw
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# The game and the pin call these when their numbers change; st_draw finds
# whatever changed.
st_draw_game:
st_draw_pin:
	j	st_draw

# st_draw(): redraw the fields whose value changed since they were last drawn.
# s0 = st_last (field n's last value is at 4n), s1 = the field's current
# value, s2 = this algorithm's st_algo_tab row.
#   0 algorithm (name, complexity text)   1 maze   2 V   3 E   4 H or R
#   5 bound   6 ops used   7 percent   8 status   9 expanded   10 frontier
#   11 peak   12 steps   13 cost   14 time   15 speed   16 score
#   17 base work   18 walls left   19 high score   20 round   21 game lines
#   22 baseline run caption   23 your work
st_draw:
	addiu	$sp, $sp, -20
	sw	$ra, 16($sp)
	sw	$s0, 12($sp)
	sw	$s1, 8($sp)
	sw	$s2, 4($sp)
	sw	$s3, 0($sp)
	la	$s0, st_last
	lw	$t0, srch_algo
	sll	$s2, $t0, 5		# 32 bytes per st_algo_tab row
	la	$t1, st_algo_tab
	addu	$s2, $s2, $t1

	lw	$s1, srch_algo		# 0: everything that depends on the algorithm
	lw	$t0, 0($s0)
	beq	$s1, $t0, st_d1
	sw	$s1, 0($s0)
	jal	st_algo_block
st_d1:
	lw	$s1, demo_layout	# 1: maze name
	lw	$t0, 4($s0)
	beq	$s1, $t0, st_d2
	sw	$s1, 4($s0)
	sll	$t0, $s1, 2
	lw	$a2, demo_layout_names($t0)
	li	$a1, 33
	li	$a3, COL_ACCENT
	jal	st_value
st_d2:
	li	$a0, 370		# 2-4: V, E, and H (or R for the DP sweep)
	li	$a1, 104
	lw	$a2, graph_v
	li	$t2, 8
	jal	st_small
	li	$a0, 418
	li	$a1, 104
	lw	$a2, graph_e
	li	$t2, 12
	jal	st_small
	lw	$a2, graph_h
	lw	$t0, 28($s2)		# bound kind 3 (DP): show R instead
	li	$t1, 3
	bne	$t0, $t1, st_d4
	lw	$a2, graph_r
st_d4:
	li	$a0, 466
	li	$a1, 104
	li	$t2, 16
	jal	st_small

	jal	st_bound		# 5: the bound for this maze
	move	$s3, $v0
	li	$a1, 126
	move	$a2, $s3
	li	$a3, COL_ACCENT
	li	$t2, 20
	jal	st_field
	lw	$t0, srch_pops		# 6: work so far
	lw	$t1, srch_scans
	addu	$t0, $t0, $t1
	lw	$t1, srch_sifts
	addu	$s1, $t0, $t1
	li	$a0, 412
	li	$a1, 137
	move	$a2, $s1
	li	$a3, COL_TEXT
	li	$t2, 24
	jal	st_fieldx
	li	$a2, 0			# 7: percent of the bound
	beqz	$s3, st_d7
	li	$t0, 100
	mul	$t0, $s1, $t0
	divu	$t0, $s3
	mflo	$a2
st_d7:
	li	$a0, 478
	li	$a1, 137
	li	$t2, 28
	jal	st_small

	jal	st_status_code		# 8: status
	move	$s1, $v0
	lw	$t0, 32($s0)
	beq	$s1, $t0, st_d9
	sw	$s1, 32($s0)
	sll	$t0, $s1, 2
	lw	$a2, st_status_tab($t0)
	lw	$a3, st_status_col($t0)
	li	$a1, 165
	jal	st_value
st_d9:
	lw	$a2, srch_expanded	# 9-15: the live run
	li	$a1, 176
	li	$a3, COL_TEXT
	li	$t2, 36
	jal	st_field
	lw	$a2, srch_frcount
	li	$a1, 187
	li	$a3, COL_TEXT
	li	$t2, 40
	jal	st_field
	lw	$a2, srch_frmax
	li	$a1, 198
	li	$a3, COL_TEXT
	li	$t2, 44
	jal	st_field
	lw	$a2, path_len
	li	$a1, 209
	li	$a3, COL_TEXT
	li	$t2, 48
	jal	st_field
	lw	$a2, path_cost
	li	$a1, 220
	li	$a3, COL_TEXT
	li	$t2, 52
	jal	st_field
	lw	$a2, demo_elapsed
	li	$a1, 231
	li	$a3, COL_TEXT
	li	$t2, 56
	jal	st_field
	lw	$t0, demo_speed
	li	$a2, 1
	sllv	$a2, $a2, $t0		# steps per frame
	li	$a1, 242
	li	$a3, COL_TEXT
	li	$t2, 60
	jal	st_field

	li	$s1, GM_NONE		# 16: score, 2x (signed; GM_NONE, GM_BLOCKED)
	lw	$t0, gm_on
	beqz	$t0, st_d16v
	lw	$s1, gm_last
st_d16v:
	lw	$t0, 64($s0)
	beq	$s1, $t0, st_d17
	sw	$s1, 64($s0)
	move	$a0, $s1
	jal	st_score_text		# v0 = 7 characters, a3 = its color
	move	$a2, $v0
	li	$a0, 424
	li	$a1, 270
	jal	st_text2
st_d17:
	li	$a2, -1			# 23: your last run's work
	lw	$t0, gm_on
	beqz	$t0, st_d23v
	lw	$a2, gm_wlast
st_d23v:
	li	$a1, 288
	li	$a3, COL_TEXT
	li	$t2, 92
	jal	st_field
	li	$a2, -1			# 17: the baseline's work, once the round is on
	lw	$t0, gm_on
	beqz	$t0, st_d17v
	lw	$a2, gm_base
st_d17v:
	li	$a1, 299
	li	$a3, COL_TEXT
	li	$t2, 68
	jal	st_field
	lw	$a2, gm_left		# 18-19
	li	$a1, 310
	li	$a3, COL_TEXT
	li	$t2, 72
	jal	st_field
	lw	$a2, gm_high
	li	$a1, 321
	li	$a3, COL_ACCENT
	li	$t2, 76
	jal	st_field
	jal	st_round_code		# 20: round state
	move	$s1, $v0
	lw	$t0, 80($s0)
	beq	$s1, $t0, st_d21
	sw	$s1, 80($s0)
	sll	$t0, $s1, 2
	lw	$a2, st_round_tab($t0)
	lw	$a3, st_round_col($t0)
	li	$a1, 332
	jal	st_value
st_d21:
	lw	$s1, gm_nopath		# 21: the two lines under the title
	lw	$t0, 84($s0)
	beq	$s1, $t0, st_d22
	sw	$s1, 84($s0)
	la	$a2, st_m_p0
	li	$a3, COL_TEXT
	beqz	$s1, st_d21a
	la	$a2, st_m_n0
	li	$a3, COL_BAD
st_d21a:
	li	$a0, ST_CX
	li	$a1, 375
	jal	st_text
	la	$a2, st_m_p1
	li	$a3, COL_DIM
	beqz	$s1, st_d21b
	la	$a2, st_m_n1
	li	$a3, COL_TEXT
st_d21b:
	li	$a0, ST_CX
	li	$a1, 386
	jal	st_text
st_d22:
	jal	st_pin_caption		# 22: the baseline run's numbers
	lw	$s3, 0($sp)
	lw	$s2, 4($sp)
	lw	$s1, 8($sp)
	lw	$s0, 12($sp)
	lw	$ra, 16($sp)
	addiu	$sp, $sp, 20
	jr	$ra

# st_algo_block(): the name rows and the complexity text for the selected
# algorithm (s2 = its st_algo_tab row). Called from st_draw.
st_algo_block:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	li	$a0, ST_X		# short name, 2x
	li	$a1, 4
	la	$a2, st_blank12
	li	$a3, COL_ACCENT
	jal	st_text2
	jal	srch_desc
	lw	$a2, D_NAME($v0)
	li	$a0, ST_X
	li	$a1, 4
	li	$a3, COL_ACCENT
	jal	st_text2
	li	$a0, ST_X		# full name
	li	$a1, 22
	la	$a2, st_blank25
	li	$a3, COL_TEXT
	jal	st_text
	li	$a0, ST_X
	li	$a1, 22
	lw	$a2, 0($s2)
	li	$a3, COL_TEXT
	jal	st_text
	lw	$a2, 4($s2)		# time, space, frontier
	li	$a1, 60
	li	$a3, COL_TEXT
	jal	st_value
	lw	$a2, 8($s2)
	li	$a1, 71
	li	$a3, COL_TEXT
	jal	st_value
	lw	$a2, 12($s2)
	li	$a1, 82
	li	$a3, COL_TEXT
	jal	st_value
	lw	$a2, 16($s2)		# optimal, in green or red
	lw	$a3, 20($s2)
	li	$a1, 93
	jal	st_value
	lw	$a2, 24($s2)		# the bound's formula
	li	$a1, 115
	li	$a3, COL_TEXT
	jal	st_value
	la	$a2, st_l_h		# H for the heap's height, R for the DP sweep
	lw	$t0, 28($s2)
	li	$t1, 3
	bne	$t0, $t1, st_ab_h
	la	$a2, st_l_r
st_ab_h:
	li	$a0, 454
	li	$a1, 104
	li	$a3, COL_DIM
	jal	st_text
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# st_bound() -> v0 = the most work (pops + scans + sifts) the selected
# algorithm can do on this maze. Uses st_draw's s2 (its st_algo_tab row). Leaf.
#   kind 0 (BFS)               V + E
#   kind 1 (DFS, 0-1 BFS)      2E + 1
#   kind 2 (heap searches)     2E + 1 + 2(E + 1)H
#   kind 3 (DP sweep)          R
st_bound:
	lw	$t0, 28($s2)
	lw	$t1, graph_e
	lw	$t2, graph_v
	lw	$t3, graph_h
	bnez	$t0, st_b_1
	addu	$v0, $t2, $t1		# V + E
	jr	$ra
st_b_1:
	sll	$v0, $t1, 1
	addiu	$v0, $v0, 1		# 2E + 1
	li	$t4, 1
	beq	$t0, $t4, st_b_done
	li	$t4, 2
	bne	$t0, $t4, st_b_r
	addiu	$t5, $t1, 1		# + 2(E + 1)H
	mul	$t5, $t5, $t3
	sll	$t5, $t5, 1
	addu	$v0, $v0, $t5
st_b_done:
	jr	$ra
st_b_r:
	lw	$v0, graph_r
	jr	$ra

# st_field(a1 = y, a2 = value, a3 = color, t2 = byte offset of its st_last
# slot): a right-column number (6 characters at x 472), redrawn only if it
# changed. -1 draws "-". Uses st_draw's s0 = st_last.
st_field:
	li	$a0, ST_NX
# st_fieldx(a0 = x, ...): the same at another x.
st_fieldx:
	addu	$t3, $s0, $t2
	lw	$t4, 0($t3)
	beq	$a2, $t4, st_fd_same
	sw	$a2, 0($t3)
	bgez	$a2, st_num6		# tail call
	addiu	$sp, $sp, -12		# -1: "     -"
	sw	$ra, 8($sp)
	sw	$a0, 4($sp)
	sw	$a1, 0($sp)
	la	$a2, st_blank6
	jal	st_text
	lw	$a0, 4($sp)
	addiu	$a0, $a0, 30
	lw	$a1, 0($sp)
	la	$a2, st_none
	li	$a3, COL_DIM
	jal	st_text
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
st_fd_same:
	jr	$ra

# st_small(a0 = x, a1 = y, a2 = value 0..9999, t2 = st_last offset): a
# 4-character number in COL_TEXT, redrawn only if it changed.
st_small:
	addu	$t3, $s0, $t2
	lw	$t4, 0($t3)
	beq	$a2, $t4, st_sm_same
	sw	$a2, 0($t3)
	li	$a3, COL_TEXT
	j	st_num4			# tail call
st_sm_same:
	jr	$ra

# st_score_text(a0 = score, or GM_NONE / GM_BLOCKED) -> v0 = 7 characters for
# the 2x score (right-aligned, with a sign), a3 = its color. Leaf.
#   GM_NONE "-" (dim)   GM_BLOCKED "BLOCKED" (red)   > 0 "+123" (gold)
#   0 "0" (text)   < 0 "-45" (red: the walls made the search's job easier)
st_score_text:
	la	$v0, st_big
	li	$t1, 32
	sb	$t1, 0($v0)		# start from 7 spaces
	sb	$t1, 1($v0)
	sb	$t1, 2($v0)
	sb	$t1, 3($v0)
	sb	$t1, 4($v0)
	sb	$t1, 5($v0)
	sb	$t1, 6($v0)
	sb	$zero, 7($v0)
	li	$t0, GM_BLOCKED
	bne	$a0, $t0, st_sc_none
	li	$t1, 66			# BLOCKED
	sb	$t1, 0($v0)
	li	$t1, 76
	sb	$t1, 1($v0)
	li	$t1, 79
	sb	$t1, 2($v0)
	li	$t1, 67
	sb	$t1, 3($v0)
	li	$t1, 75
	sb	$t1, 4($v0)
	li	$t1, 69
	sb	$t1, 5($v0)
	li	$t1, 68
	sb	$t1, 6($v0)
	li	$a3, COL_BAD
	jr	$ra
st_sc_none:
	li	$t0, GM_NONE
	bne	$a0, $t0, st_sc_num
	li	$t1, 45			# '-': nothing scored yet
	sb	$t1, 6($v0)
	li	$a3, COL_DIM
	jr	$ra
st_sc_num:
	li	$t5, 43			# sign: '+' above 0, '-' below, none at 0
	li	$a3, COL_ACCENT
	bgtz	$a0, st_sc_mag
	li	$t5, 0
	li	$a3, COL_TEXT
	beqz	$a0, st_sc_mag
	li	$t5, 45
	li	$a3, COL_BAD
	subu	$a0, $zero, $a0		# magnitude
st_sc_mag:
	addiu	$t2, $v0, 6		# digits from the right
	li	$t3, 10
st_sc_dig:
	divu	$a0, $t3
	mfhi	$t4
	mflo	$a0
	addiu	$t4, $t4, 48
	sb	$t4, 0($t2)
	addiu	$t2, $t2, -1
	bnez	$a0, st_sc_dig
	beqz	$t5, st_sc_done
	sb	$t5, 0($t2)		# the sign, just left of the digits
st_sc_done:
	jr	$ra

# st_pin_caption(): beside the mini map: the baseline run's algorithm,
# cells expanded, steps and score, so its score can be checked. Redrawn only
# when it changes. Uses st_draw's s0 = st_last (slot 22).
st_pin_caption:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s1, 0($sp)
	li	$s1, 0			# key: exp, steps, algo + 1 (never 0)
	lw	$t0, demo_pin_valid
	beqz	$t0, st_pc_key
	lw	$s1, demo_pin_exp
	sll	$s1, $s1, 11
	lw	$t0, demo_pin_steps	# < 1024
	or	$s1, $s1, $t0
	sll	$s1, $s1, 4
	lw	$t0, demo_pin_algo
	addiu	$t0, $t0, 1
	or	$s1, $s1, $t0
st_pc_key:
	lw	$t0, 88($s0)
	beq	$s1, $t0, st_pc_done
	sw	$s1, 88($s0)
	li	$a0, ST_PX		# blank the caption area (x 458..507, y 421..503)
	li	$a1, 421
	li	$a2, 50
	li	$a3, 83
	li	$t9, COL_PANEL
	jal	rend_fill_rect
	beqz	$s1, st_pc_done		# no baseline yet: blank
	lw	$t0, demo_pin_algo
	sll	$t0, $t0, 6
	la	$t1, algo_table
	addu	$t0, $t0, $t1
	lw	$a2, D_NAME($t0)
	li	$a0, ST_PX
	li	$a1, 421
	li	$a3, COL_TEXT
	jal	st_text
	li	$a0, ST_PX
	li	$a1, 435
	la	$a2, st_l_pexp
	li	$a3, COL_DIM
	jal	st_text
	li	$a0, ST_PX
	li	$a1, 446
	lw	$a2, demo_pin_exp
	li	$a3, COL_TEXT
	jal	st_num4
	li	$a0, ST_PX
	li	$a1, 460
	la	$a2, st_l_psteps
	li	$a3, COL_DIM
	jal	st_text
	li	$a0, ST_PX
	li	$a1, 471
	lw	$a2, demo_pin_steps
	li	$a3, COL_TEXT
	jal	st_num4
	li	$a0, ST_PX
	li	$a1, 485
	la	$a2, st_l_pscore
	li	$a3, COL_DIM
	jal	st_text
	lw	$a2, demo_pin_steps	# scored like every run: expanded + 2 per step
	li	$t0, GAME_STEP_PTS
	mul	$a2, $a2, $t0
	lw	$t0, demo_pin_exp
	addu	$a2, $a2, $t0
	li	$a0, ST_PX
	li	$a1, 496
	li	$a3, COL_ACCENT
	jal	st_num4
st_pc_done:
	lw	$s1, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_round_code() -> v0: 0 playing, 1 baseline run, 2 no path to play, 3 none.
# Leaf.
st_round_code:
	li	$v0, 0
	lw	$t0, gm_on
	bnez	$t0, st_rc_done
	li	$v0, 1
	lw	$t0, demo_gbase
	bnez	$t0, st_rc_done
	li	$v0, 2
	lw	$t0, gm_nopath
	bnez	$t0, st_rc_done
	li	$v0, 3
st_rc_done:
	jr	$ra

# st_status_code() -> v0: 0 ready, 1 running, 2 paused, 3 found, 4 no path. Leaf.
st_status_code:
	lw	$t0, srch_status
	li	$v0, 3
	li	$t1, ST_FOUND
	beq	$t0, $t1, st_sc2_done
	li	$v0, 4
	li	$t1, ST_NOPATH
	beq	$t0, $t1, st_sc2_done
	li	$v0, 1
	lw	$t1, demo_running
	bnez	$t1, st_sc2_done
	li	$v0, 0
	lw	$t1, srch_expanded
	beqz	$t1, st_sc2_done
	li	$v0, 2
st_sc2_done:
	jr	$ra
