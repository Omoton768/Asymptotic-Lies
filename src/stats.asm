# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# stats.asm: the game's numbers, the search's numbers, the color key and the
# controls, drawn as pixel text on the Bitmap Display's panel. Demo build only.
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
# Panel layout (render.asm draws the grid, the panel background and the mini
# map). Text is 5x7 glyphs, 6 pixels per character:
#   right column, x 418..507 (15 characters), rows at y = 3 + 9k:
#     rows  0-3   ALGO, MAZE, ROUND, STATUS (text values at x 460)
#     rows  5-8   SCORE, BASELINE, WALLS LEFT, HIGH SCORE (numbers at x 484)
#     rows 10-15  EXPANDED, FRONTIER, PEAK, STEPS, COST, SPEED
#     rows 17-24  the color key
#     rows 41-44  the baseline run's caption, just above its mini map
#   bottom strip, x 4..411 (68 characters), rows at y = 421 + 9k: the controls
#
# Each field remembers the value it last drew (st_last); st_draw only redraws
# fields that changed, since every pixel store makes the display repaint.

.eqv ST_X	418		# right column: labels
.eqv ST_VX	460		# right column: text values, up to 8 characters
.eqv ST_NX	484		# right column: numbers, 4 digits right-aligned
.eqv ST_CX	4		# bottom strip: controls
.eqv ST_CY	421		# bottom strip: first row
.eqv ST_UNKNOWN	0x7FFFFFFF	# an st_last value that matches nothing: redraw

	.data
	.align 2
st_last:	.word -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
st_num:		.space 12		# number-to-text scratch
st_l_algo:	.asciiz "ALGO"
st_l_maze:	.asciiz "MAZE"
st_l_round:	.asciiz "ROUND"
st_l_status:	.asciiz "STATUS"
st_l_score:	.asciiz "SCORE"
st_l_base:	.asciiz "BASELINE"
st_l_left:	.asciiz "WALLS LEFT"
st_l_high:	.asciiz "HIGH SCORE"
st_l_exp:	.asciiz "EXPANDED"
st_l_front:	.asciiz "FRONTIER"
st_l_peak:	.asciiz "PEAK"
st_l_steps:	.asciiz "STEPS"
st_l_cost:	.asciiz "COST"
st_l_speed:	.asciiz "SPEED"
st_l_pin:	.asciiz "BASELINE RUN"
st_lg0:		.asciiz "START"
st_lg1:		.asciiz "GOAL"
st_lg2:		.asciiz "WALL"
st_lg3:		.asciiz "YOUR WALL"
st_lg4:		.asciiz "FRONTIER"
st_lg5:		.asciiz "EXPANDED"
st_lg6:		.asciiz "PATH"
st_lg7:		.asciiz "COSTLY CELL"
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
st_dash:	.asciiz "   -"
st_blank4:	.asciiz "    "
st_blocked:	.asciiz "BLOCKED "	# 8 characters: covers a "-" at x 502
st_blank8:	.asciiz "        "
st_blank15:	.asciiz "               "
# controls strip lines, padded to 68 characters so each one covers the last
st_cp0:	.asciiz "STUMP THE SEARCH: ADD WALLS SO THE SEARCH WORKS HARDER              "
st_cp1:	.asciiz "SCORE = EXPANDED + 2 PER STEP.  BLOCKING THE GOAL SCORES NOTHING.   "
st_cp2:	.asciiz "                                                                    "
st_cp3:	.asciiz "WASD MOVE   X ADD/REMOVE A WALL   SPACE RUN + SCORE   N STEP        "
st_cp4:	.asciiz "R RESET THE RUN   C CLEAR MY WALLS   +/- SPEED   Q QUIT             "
st_cp5:	.asciiz "NEW ROUND:   1-7 ALGORITHM   L NEXT MAZE   M RANDOM MAZE            "
st_cp6:	.asciiz "1 BFS  2 DFS  3 DIJKSTRA  4 A*  5 GREEDY  6 0-1 BFS  7 DP SWEEP     "
st_cn0:	.asciiz "NO PATH: THIS ALGORITHM FINDS NO ROUTE THROUGH THIS MAZE            "
st_cn1:	.asciiz "PICK ANOTHER ALGORITHM (1-7) OR MAZE (L, M) TO START A ROUND        "
st_cn2:	.asciiz "                                                                    "
st_cn3:	.asciiz "WASD MOVE   X ADD/REMOVE A WALL   SPACE RUN + SCORE   N STEP        "
st_cn4:	.asciiz "R RESET THE RUN   C CLEAR MY WALLS   +/- SPEED   Q QUIT             "
st_cn5:	.asciiz "NEW ROUND:   1-7 ALGORITHM   L NEXT MAZE   M RANDOM MAZE            "
st_cn6:	.asciiz "1 BFS  2 DFS  3 DIJKSTRA  4 A*  5 GREEDY  6 0-1 BFS  7 DP SWEEP     "
	.align 2
st_status_tab:	.word st_s0, st_s1, st_s2, st_s3, st_s4
st_status_col:	.word COL_TEXT, COL_ACCENT, COL_TEXT, COL_GOOD, COL_GOAL
st_round_tab:	.word st_r0, st_r1, st_r2, st_r3
st_round_col:	.word COL_GOOD, COL_ACCENT, COL_GOAL, COL_DIM
st_ctl_tab:	.word st_cp, st_cn	# playing, no path to play
# controls strip: (string, color) per row, 0-terminated; both are 7 rows
st_cp:
	.word st_cp0, COL_ACCENT
	.word st_cp1, COL_TEXT
	.word st_cp2, COL_TEXT
	.word st_cp3, COL_TEXT
	.word st_cp4, COL_TEXT
	.word st_cp5, COL_TEXT
	.word st_cp6, COL_DIM
	.word 0
st_cn:
	.word st_cn0, COL_GOAL
	.word st_cn1, COL_TEXT
	.word st_cn2, COL_TEXT
	.word st_cn3, COL_TEXT
	.word st_cn4, COL_TEXT
	.word st_cn5, COL_TEXT
	.word st_cn6, COL_DIM
	.word 0
# static labels: (string, x, y, color), 0-terminated
st_static:
	.word st_l_algo, ST_X, 3, COL_DIM
	.word st_l_maze, ST_X, 12, COL_DIM
	.word st_l_round, ST_X, 21, COL_DIM
	.word st_l_status, ST_X, 30, COL_DIM
	.word st_l_score, ST_X, 48, COL_DIM
	.word st_l_base, ST_X, 57, COL_DIM
	.word st_l_left, ST_X, 66, COL_DIM
	.word st_l_high, ST_X, 75, COL_DIM
	.word st_l_exp, ST_X, 93, COL_DIM
	.word st_l_front, ST_X, 102, COL_DIM
	.word st_l_peak, ST_X, 111, COL_DIM
	.word st_l_steps, ST_X, 120, COL_DIM
	.word st_l_cost, ST_X, 129, COL_DIM
	.word st_l_speed, ST_X, 138, COL_DIM
	.word st_lg0, 428, 156, COL_DIM
	.word st_lg1, 428, 165, COL_DIM
	.word st_lg2, 428, 174, COL_DIM
	.word st_lg3, 428, 183, COL_DIM
	.word st_lg4, 428, 192, COL_DIM
	.word st_lg5, 428, 201, COL_DIM
	.word st_lg6, 428, 210, COL_DIM
	.word st_lg7, 428, 219, COL_DIM
	.word st_l_pin, ST_X, 372, COL_DIM
	.word 0
# color key swatches: (x, y, color), 0-terminated
st_swatches:
	.word ST_X, 156, COL_START
	.word ST_X, 165, COL_GOAL
	.word ST_X, 174, COL_WALL
	.word ST_X, 183, COL_MYWALL
	.word ST_X, 192, 0x002ECCA4
	.word ST_X, 201, 0x005665B0
	.word ST_X, 210, COL_PATH
	.word ST_X, 219, 0x00795F49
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
	.byte 0, 0, 0, 0, 0, 0, 0, 0	# (blank) '%'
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
	addiu	$t1, $t0, -97		# lowercase -> uppercase
	sltiu	$t1, $t1, 26
	beqz	$t1, st_t_upper
	addiu	$t0, $t0, -32
st_t_upper:
	addiu	$t0, $t0, -32		# glyph index: ' ' = 0 ... 'Z' = 58
	sltiu	$t1, $t0, 59
	bnez	$t1, st_t_known
	li	$t0, 0			# no glyph: draw a space
st_t_known:
	sll	$t0, $t0, 3		# 8 bytes per glyph
	la	$t2, st_font
	addu	$t2, $t2, $t0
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

# st_numat(a0 = x, a1 = y, a2 = value 0..9999, a3 = color): 4 characters,
# right-aligned. (Every value shown fits: cells, steps, costs and scores stay
# under 10000.)
st_numat:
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

# st_value(a1 = y, a2 = string of up to 8 characters, a3 = color): a text
# value in the right column (x 460): blank the old one, then draw this one.
st_value:
	addiu	$sp, $sp, -12
	sw	$ra, 8($sp)
	sw	$a2, 4($sp)
	sw	$a1, 0($sp)
	li	$a0, ST_VX
	la	$a2, st_blank8
	jal	st_text
	li	$a0, ST_VX
	lw	$a1, 0($sp)
	lw	$a2, 4($sp)
	jal	st_text
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
	jr	$ra

# st_full(): draw all static text and swatches, then every field.
# Called once at startup (render.asm has already filled the panel background).
st_full:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	la	$s0, st_static
st_f_text:
	lw	$a2, 0($s0)
	beqz	$a2, st_f_sw
	lw	$a0, 4($s0)
	lw	$a1, 8($s0)
	lw	$a3, 12($s0)
	jal	st_text
	addiu	$s0, $s0, 16
	j	st_f_text
st_f_sw:
	la	$s0, st_swatches
st_f_swl:
	lw	$a0, 0($s0)
	beqz	$a0, st_f_fields
	lw	$a1, 4($s0)
	lw	$a2, 8($s0)
	jal	st_swatch
	addiu	$s0, $s0, 12
	j	st_f_swl
st_f_fields:
	li	$t0, ST_UNKNOWN		# forget what was drawn: draw every field
	la	$t1, st_last
	li	$t2, 20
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
# s0 = st_last (field n's last value is at 4n), s1 = the field's current value.
st_draw:
	addiu	$sp, $sp, -12
	sw	$ra, 8($sp)
	sw	$s0, 4($sp)
	sw	$s1, 0($sp)
	la	$s0, st_last

	lw	$s1, srch_algo		# 0: algorithm name
	lw	$t0, 0($s0)
	beq	$s1, $t0, st_d1
	sw	$s1, 0($s0)
	jal	srch_desc
	lw	$a2, D_NAME($v0)
	li	$a1, 3
	li	$a3, COL_ACCENT
	jal	st_value
st_d1:
	lw	$s1, demo_layout	# 1: layout name
	lw	$t0, 4($s0)
	beq	$s1, $t0, st_d2
	sw	$s1, 4($s0)
	sll	$t0, $s1, 2
	lw	$a2, demo_layout_names($t0)
	li	$a1, 12
	li	$a3, COL_ACCENT
	jal	st_value
st_d2:
	jal	st_round_code		# 2: round state
	move	$s1, $v0
	lw	$t0, 8($s0)
	beq	$s1, $t0, st_d3
	sw	$s1, 8($s0)
	sll	$t0, $s1, 2
	lw	$a2, st_round_tab($t0)
	lw	$a3, st_round_col($t0)
	li	$a1, 21
	jal	st_value
st_d3:
	jal	st_status_code		# 3: status
	move	$s1, $v0
	lw	$t0, 12($s0)
	beq	$s1, $t0, st_d4
	sw	$s1, 12($s0)
	sll	$t0, $s1, 2
	lw	$a2, st_status_tab($t0)
	lw	$a3, st_status_col($t0)
	li	$a1, 30
	jal	st_value
st_d4:
	li	$a2, -1			# 4: score (-1 none yet, -2 blocked)
	lw	$t0, gm_on
	beqz	$t0, st_d4v
	lw	$a2, gm_last
st_d4v:
	li	$a1, 48
	li	$a3, COL_ACCENT
	li	$t2, 16
	jal	st_maybe
	li	$a2, -1			# 5: baseline score, once the round is on
	lw	$t0, gm_on
	beqz	$t0, st_d5v
	lw	$a2, gm_base
st_d5v:
	li	$a1, 57
	li	$a3, COL_TEXT
	li	$t2, 20
	jal	st_maybe
	lw	$a2, gm_left		# 6: walls the player can still add
	li	$a1, 66
	li	$t2, 24
	jal	st_field
	lw	$a2, gm_high		# 7: high score (this session)
	li	$a1, 75
	li	$t2, 28
	jal	st_field
	lw	$a2, srch_expanded	# 8-13: the search
	li	$a1, 93
	li	$t2, 32
	jal	st_field
	lw	$a2, srch_frcount
	li	$a1, 102
	li	$t2, 36
	jal	st_field
	lw	$a2, srch_frmax
	li	$a1, 111
	li	$t2, 40
	jal	st_field
	lw	$a2, path_len
	li	$a1, 120
	li	$t2, 44
	jal	st_field
	lw	$a2, path_cost
	li	$a1, 129
	li	$t2, 48
	jal	st_field
	lw	$t0, demo_speed
	li	$a2, 1
	sllv	$a2, $a2, $t0		# steps per frame
	li	$a1, 138
	li	$t2, 52
	jal	st_field

	lw	$s1, gm_nopath		# 14: which controls: playing, or no path
	lw	$t0, 56($s0)
	beq	$s1, $t0, st_d15
	sw	$s1, 56($s0)
	jal	st_controls
st_d15:
	li	$s1, 0			# 15: baseline run caption
	lw	$t0, demo_pin_valid
	beqz	$t0, st_d15c
	lw	$s1, demo_pin_exp	# key: exp, steps, algo + 1 (never 0)
	sll	$s1, $s1, 11
	lw	$t0, demo_pin_steps	# < 1024
	or	$s1, $s1, $t0
	sll	$s1, $s1, 4
	lw	$t0, demo_pin_algo
	addiu	$t0, $t0, 1
	or	$s1, $s1, $t0
st_d15c:
	lw	$t0, 60($s0)
	beq	$s1, $t0, st_d_done
	sw	$s1, 60($s0)
	li	$a0, ST_X		# clear the caption's three rows
	li	$a1, 381
	la	$a2, st_blank15
	jal	st_text
	li	$a0, ST_X
	li	$a1, 390
	la	$a2, st_blank15
	jal	st_text
	li	$a0, ST_X
	li	$a1, 399
	la	$a2, st_blank15
	jal	st_text
	la	$a2, st_none		# its algorithm, or "-"
	li	$a3, COL_DIM
	beqz	$s1, st_d15n
	lw	$t0, demo_pin_algo
	sll	$t0, $t0, 6
	la	$t1, algo_table
	addu	$t0, $t0, $t1
	lw	$a2, D_NAME($t0)
	li	$a3, COL_ACCENT
st_d15n:
	li	$a0, ST_X
	li	$a1, 381
	jal	st_text
	beqz	$s1, st_d_done
	li	$a0, ST_X		# and its numbers, so the baseline score can
	li	$a1, 390		# be checked: EXPANDED + 2 * STEPS
	la	$a2, st_l_exp
	li	$a3, COL_DIM
	jal	st_text
	li	$a0, ST_X
	li	$a1, 399
	la	$a2, st_l_steps
	li	$a3, COL_DIM
	jal	st_text
	li	$a0, ST_NX
	li	$a1, 390
	lw	$a2, demo_pin_exp
	li	$a3, COL_TEXT
	jal	st_numat
	li	$a0, ST_NX
	li	$a1, 399
	lw	$a2, demo_pin_steps
	li	$a3, COL_TEXT
	jal	st_numat
st_d_done:
	lw	$s1, 0($sp)
	lw	$s0, 4($sp)
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
	jr	$ra

# st_field(a1 = y, a2 = value, t2 = byte offset of its st_last slot): draw the
# number in the right column if it changed. Uses st_draw's s0 = st_last.
st_field:
	addu	$t3, $s0, $t2
	lw	$t4, 0($t3)
	beq	$a2, $t4, st_fd_same
	sw	$a2, 0($t3)
	li	$a0, ST_NX
	li	$a3, COL_TEXT
	j	st_numat		# tail call
st_fd_same:
	jr	$ra

# st_maybe(a1 = y, a2 = value, a3 = color, t2 = byte offset of its st_last
# slot): a number that may be missing: -1 draws "-", -2 draws BLOCKED (which
# is longer, so it starts at x 460). Only touches its own characters, so
# labels up to 10 characters long stay whole. Redraws only if it changed.
# Uses st_draw's s0 = st_last.
st_maybe:
	addu	$t3, $s0, $t2
	lw	$t4, 0($t3)
	beq	$a2, $t4, st_my_same
	sw	$a2, 0($t3)
	addiu	$sp, $sp, -16
	sw	$ra, 12($sp)
	sw	$a1, 8($sp)
	sw	$a2, 4($sp)
	sw	$a3, 0($sp)
	li	$t0, -2			# BLOCKED was there: clear its first 4 characters
	bne	$t4, $t0, st_my_kind
	li	$a0, ST_VX
	la	$a2, st_blank4
	jal	st_text
	lw	$a2, 4($sp)
st_my_kind:
	li	$a0, ST_NX
	la	$t0, st_dash
	li	$t1, COL_DIM
	li	$t4, -1
	beq	$a2, $t4, st_my_text
	li	$a0, ST_VX
	la	$t0, st_blocked
	li	$t1, COL_GOAL
	li	$t4, -2
	beq	$a2, $t4, st_my_text
	li	$a0, ST_NX		# a number, right-aligned in 4 characters
	lw	$a1, 8($sp)
	lw	$a3, 0($sp)
	jal	st_numat
	j	st_my_done
st_my_text:
	lw	$a1, 8($sp)
	move	$a2, $t0
	move	$a3, $t1
	jal	st_text
st_my_done:
	lw	$ra, 12($sp)
	addiu	$sp, $sp, 16
st_my_same:
	jr	$ra

# st_controls(): draw the controls strip: the playing set, or the no-path set
# (st_last[14] says which). Uses st_draw's s0 = st_last.
st_controls:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s1, 0($sp)
	lw	$t0, 56($s0)
	sll	$t0, $t0, 2
	lw	$s1, st_ctl_tab($t0)
	li	$a1, ST_CY
st_ct_line:
	lw	$a2, 0($s1)
	beqz	$a2, st_ct_done
	lw	$a3, 4($s1)
	li	$a0, ST_CX
	jal	st_text			# leaves a1 alone
	addiu	$s1, $s1, 8
	addiu	$a1, $a1, 9
	j	st_ct_line
st_ct_done:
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
	beq	$t0, $t1, st_sc_done
	li	$v0, 4
	li	$t1, ST_NOPATH
	beq	$t0, $t1, st_sc_done
	li	$v0, 1
	lw	$t1, demo_running
	bnez	$t1, st_sc_done
	li	$v0, 0
	lw	$t1, srch_expanded
	beqz	$t1, st_sc_done
	li	$v0, 2
st_sc_done:
	jr	$ra
