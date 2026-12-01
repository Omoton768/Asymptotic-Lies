# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# stats.asm: live stats and the controls legend, drawn as pixel text on the
# right half of the Bitmap Display. Demo build only.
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
# Right half layout (x 256..511):
#   y   0..127  text: 14 rows of 5x7 glyphs on a 6x9 grid, starting at (260, 3)
#               rows 0-5 live stats, row 6-8 the game, rows 9-13 the controls
#               (the controls switch to the game's keys during a round)
#   y 128..255  left: the pinned run as a 128x128 mini map (render.asm)
#               right (x 390..): pinned run caption and the color legend
#
# Each field remembers the value it last drew (st_last); st_draw only redraws
# fields that changed, since every pixel store makes the display repaint.

	.data
	.align 2
st_last:	.word -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
st_num:		.space 12		# number-to-text scratch
st_cn0:	.asciiz "1-7 ALGO  SPACE RUN  N STEP  R RESET     "
st_cn1:	.asciiz "L NEXT MAZE  V PIN  T MOVES  +/- SPEED   "
st_cn2:	.asciiz "H GAME  M RANDOM  G WEIGHTS  C CLEAR     "
st_cn3:	.asciiz "E EDIT  Q QUIT  SHIFT+S SAVE  SHIFT+W LOG"
st_cn4:	.asciiz "EDIT: WASD X 0-9 P/O B=START G=GOAL      "
st_cg0:	.asciiz "GAME: WASD MOVE  X ADD/REMOVE A WALL     "
st_cg1:	.asciiz "SPACE RUN + SCORE  R RESET  N STEP       "
st_cg2:	.asciiz "L NEW ROUND ON THE NEXT MAZE             "
st_cg3:	.asciiz "H END ROUND  +/- SPEED  Q QUIT           "
st_cg4:	.asciiz "RED WALLS ARE YOURS: X TAKES ONE BACK    "
st_hint0:	.asciiz "PRESS H TO PLAY STUMP THE SEARCH:    "
st_hint1:	.asciiz "ADD WALLS SO THE SEARCH WORKS HARDER "
st_blank37:	.asciiz "                                     "
st_l0:	.asciiz "ALGO"
st_l1:	.asciiz "MAZE"
st_l2:	.asciiz "MODE"
st_l3:	.asciiz "STATUS"
st_l4:	.asciiz "EXPANDED"
st_l5:	.asciiz "FRONTIER"
st_l6:	.asciiz "PEAK"
st_l7:	.asciiz "STEPS"
st_l8:	.asciiz "COST"
st_l9:	.asciiz "SPEED"
st_l10:	.asciiz "MOVES"
st_l11:	.asciiz "CURSOR"
st_l12:	.asciiz "GAME"
st_l13:	.asciiz "HIGH SCORE"
st_pinlbl:	.asciiz "PINNED RUN (V):"
st_explbl:	.asciiz "EXP"
st_lg0:	.asciiz "START"
st_lg1:	.asciiz "GOAL"
st_lg2:	.asciiz "WALL"
st_lg3:	.asciiz "YOUR WALL (GAME)"
st_lg4:	.asciiz "FRONTIER"
st_lg5:	.asciiz "EXPANDED"
st_lg6:	.asciiz "PATH"
st_lg7:	.asciiz "COSTLY CELL"
st_g_score:	.asciiz "SCORE"
st_g_base:	.asciiz "BASELINE"
st_g_left:	.asciiz "WALLS LEFT"
st_g_placed:	.asciiz "PLACED"
st_m0:		.asciiz "4-WAY     "
st_m1:		.asciiz "RIGHT+DOWN"
st_s0:		.asciiz "READY   "
st_s1:		.asciiz "RUNNING "
st_s2:		.asciiz "PAUSED  "
st_s3:		.asciiz "FOUND   "
st_s4:		.asciiz "NO PATH "
st_md0:		.asciiz "EXPLORE  "
st_md1:		.asciiz "EDIT     "
st_md2:		.asciiz "GAME     "
st_md3:		.asciiz "BASELINE "
st_on:		.asciiz "ON "
st_off:		.asciiz "OFF"
st_blank9:	.asciiz "         "
st_nocur:	.asciiz "   -   "
st_none:	.asciiz "NONE     "
st_dash6:	.asciiz "     -"
st_blocked:	.asciiz "BLOCKED"
st_mod:		.asciiz "*"
st_nomod:	.asciiz " "
st_cur:		.space 8		# "RR,CC B"
	.align 2
st_status_tab:	.word st_s0, st_s1, st_s2, st_s3, st_s4
st_mode_tab:	.word st_md0, st_md1, st_md2, st_md3
st_ctl_normal:	.word st_cn0, st_cn1, st_cn2, st_cn3, st_cn4
st_ctl_game:	.word st_cg0, st_cg1, st_cg2, st_cg3, st_cg4
# static labels: (string, x, y, color), 0-terminated
st_static:
	.word st_l0, 260, 3, COL_DIM
	.word st_l1, 380, 3, COL_DIM
	.word st_l2, 260, 12, COL_DIM
	.word st_l3, 380, 12, COL_DIM
	.word st_l4, 260, 21, COL_DIM
	.word st_l5, 380, 21, COL_DIM
	.word st_l6, 260, 30, COL_DIM
	.word st_l7, 380, 30, COL_DIM
	.word st_l8, 260, 39, COL_DIM
	.word st_l9, 380, 39, COL_DIM
	.word st_l10, 260, 48, COL_DIM
	.word st_l11, 380, 48, COL_DIM
	.word st_l12, 260, 57, COL_DIM
	.word st_l13, 380, 57, COL_DIM
	.word st_pinlbl, 390, 131, COL_DIM
	.word st_lg0, 398, 167, COL_DIM
	.word st_lg1, 398, 176, COL_DIM
	.word st_lg2, 398, 185, COL_DIM
	.word st_lg3, 398, 194, COL_DIM
	.word st_lg4, 398, 203, COL_DIM
	.word st_lg5, 398, 212, COL_DIM
	.word st_lg6, 398, 221, COL_DIM
	.word st_lg7, 398, 230, COL_DIM
		.word 0
# legend swatches: (x, y, color), 0-terminated
st_swatches:
	.word 390, 168, COL_START
	.word 390, 177, COL_GOAL
	.word 390, 186, COL_WALL
	.word 390, 195, COL_MYWALL
	.word 390, 204, 0x002ECCA4
	.word 390, 213, 0x005665B0
	.word 390, 222, COL_PATH
	.word 390, 231, 0x00795F49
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

# st_numat(a0 = x, a1 = y, a2 = value >= 0, a3 = color): right-aligned in 6 chars.
st_numat:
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

# st_swatch(a0 = x, a1 = y, a2 = color): 5x5 color square. Leaf.
st_swatch:
	la	$t0, imageBuffer
	sll	$t1, $a1, 11
	addu	$t0, $t0, $t1
	sll	$t1, $a0, 2
	addu	$t0, $t0, $t1
	li	$t2, 5
st_sw_row:
	sw	$a2, 0($t0)
	sw	$a2, 4($t0)
	sw	$a2, 8($t0)
	sw	$a2, 12($t0)
	sw	$a2, 16($t0)
	addiu	$t0, $t0, 2048
	addiu	$t2, $t2, -1
	bnez	$t2, st_sw_row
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
	li	$t0, -1			# forget what was drawn: draw every field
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
# s0 = st_last, s1 = the field's current value.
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
	li	$a0, 296
	li	$a1, 3
	la	$a2, st_blank9
	li	$a3, COL_TEXT
	jal	st_text
	jal	srch_desc
	lw	$a2, D_NAME($v0)
	li	$a0, 296
	li	$a1, 3
	li	$a3, COL_ACCENT
	jal	st_text
st_d1:
	lw	$s1, demo_layout	# 1: layout name (+ '*' once edited)
	lw	$t1, demo_modified
	sll	$t1, $t1, 8
	or	$s1, $s1, $t1
	lw	$t0, 4($s0)
	beq	$s1, $t0, st_d2
	sw	$s1, 4($s0)
	andi	$t0, $s1, 255
	sll	$t0, $t0, 2
	lw	$a2, demo_layout_names($t0)
	li	$a0, 416
	li	$a1, 3
	li	$a3, COL_ACCENT
	jal	st_text
	la	$a2, st_nomod
	srl	$t0, $s1, 8
	beqz	$t0, st_d1m
	la	$a2, st_mod
st_d1m:
	li	$a0, 470
	li	$a1, 3
	li	$a3, COL_ACCENT
	jal	st_text
st_d2:
	li	$s1, 2			# 2: mode: GAME, BASELINE, EDIT, EXPLORE
	lw	$t0, gm_on
	bnez	$t0, st_d2s
	li	$s1, 3
	lw	$t0, demo_gbase
	bnez	$t0, st_d2s
	lw	$s1, in_edit		# 1 = edit, 0 = explore
st_d2s:
	lw	$t0, 8($s0)
	beq	$s1, $t0, st_d3
	sw	$s1, 8($s0)
	sll	$t0, $s1, 2
	lw	$a2, st_mode_tab($t0)
	li	$a0, 296
	li	$a1, 12
	li	$a3, COL_TEXT
	jal	st_text
st_d3:
	jal	st_status_code		# 3: status
	move	$s1, $v0
	lw	$t0, 12($s0)
	beq	$s1, $t0, st_d4
	sw	$s1, 12($s0)
	sll	$t0, $s1, 2
	lw	$a2, st_status_tab($t0)
	li	$a0, 422
	li	$a1, 12
	li	$a3, COL_TEXT
	jal	st_text
st_d4:
	lw	$a2, srch_expanded	# 4-9: numbers
	li	$a0, 326
	li	$a1, 21
	li	$t2, 16
	jal	st_field
	lw	$a2, srch_frcount
	li	$a0, 446
	li	$a1, 21
	li	$t2, 20
	jal	st_field
	lw	$a2, srch_frmax
	li	$a0, 326
	li	$a1, 30
	li	$t2, 24
	jal	st_field
	lw	$a2, path_len
	li	$a0, 446
	li	$a1, 30
	li	$t2, 28
	jal	st_field
	lw	$a2, path_cost
	li	$a0, 326
	li	$a1, 39
	li	$t2, 32
	jal	st_field
	lw	$t0, demo_speed
	li	$a2, 1
	sllv	$a2, $a2, $t0		# steps per frame
	li	$a0, 446
	li	$a1, 39
	li	$t2, 36
	jal	st_field

	lw	$s1, srch_moves		# 10: move set (DP is always right+down)
	lw	$t0, srch_algo
	li	$t1, A_DP
	bne	$t0, $t1, st_d10
	li	$s1, 1
st_d10:
	lw	$t0, 40($s0)
	beq	$s1, $t0, st_d11
	sw	$s1, 40($s0)
	la	$a2, st_m0
	beqz	$s1, st_d10t
	la	$a2, st_m1
st_d10t:
	li	$a0, 296
	li	$a1, 48
	li	$a3, COL_TEXT
	jal	st_text
st_d11:
	li	$s1, -2			# 11: cursor "RR,CC B" (edit or game), or "-"
	lw	$t0, in_edit
	beqz	$t0, st_d11c
	lw	$s1, in_cursor
	lw	$t1, in_brush
	addiu	$t1, $t1, 2
	sll	$t1, $t1, 10
	addu	$s1, $s1, $t1
st_d11c:
	lw	$t0, 44($s0)
	beq	$s1, $t0, st_d12
	sw	$s1, 44($s0)
	la	$a2, st_nocur
	bltz	$s1, st_d11t
	jal	st_cursor_text
	move	$a2, $v0
st_d11t:
	li	$a0, 440
	li	$a1, 48
	li	$a3, COL_TEXT
	jal	st_text
st_d12:
	lw	$s1, gm_on		# 12: game on/off -> also re-lays rows 7-13
	lw	$t0, 48($s0)
	beq	$s1, $t0, st_d13
	sw	$s1, 48($s0)
	jal	st_game_layout
st_d13:
	lw	$a2, gm_high		# 13: high score (this session)
	li	$a0, 446
	li	$a1, 57
	li	$t2, 52
	jal	st_field
	lw	$t0, gm_on		# 14-17: only while a round is on
	beqz	$t0, st_d18
	lw	$s1, gm_last		# 14: score (-1 none yet, -2 blocked)
	lw	$t0, 56($s0)
	beq	$s1, $t0, st_d15
	sw	$s1, 56($s0)
	la	$a2, st_dash6
	li	$t0, -1
	beq	$s1, $t0, st_d14t
	la	$a2, st_blocked
	li	$t0, -2
	beq	$s1, $t0, st_d14t
	li	$a0, 326
	li	$a1, 66
	move	$a2, $s1
	li	$a3, COL_ACCENT
	jal	st_numat
	j	st_d15
st_d14t:
	li	$a0, 326
	li	$a1, 66
	li	$a3, COL_ACCENT
	jal	st_text
st_d15:
	lw	$a2, gm_base		# 15: baseline
	li	$a0, 446
	li	$a1, 66
	li	$t2, 60
	jal	st_field
	lw	$a2, gm_left		# 16: walls you can still place
	li	$a0, 326
	li	$a1, 75
	li	$t2, 64
	jal	st_field
	lw	$a2, gm_left		# 17: walls placed (the ones you can take back)
	li	$t0, GAME_WALLS
	subu	$a2, $t0, $a2
	li	$a0, 446
	li	$a1, 75
	li	$t2, 68
	jal	st_field
st_d18:
	li	$s1, 0			# 18: pinned run caption
	lw	$t0, demo_pin_valid
	beqz	$t0, st_d18c
	lw	$s1, demo_pin_exp
	sll	$s1, $s1, 4
	lw	$t0, demo_pin_algo
	addiu	$t0, $t0, 1
	or	$s1, $s1, $t0
st_d18c:
	lw	$t0, 72($s0)
	beq	$s1, $t0, st_d_done
	sw	$s1, 72($s0)
	li	$a0, 390		# name, or NONE
	li	$a1, 140
	la	$a2, st_blank9
	li	$a3, COL_TEXT
	jal	st_text
	la	$a2, st_none
	beqz	$s1, st_d18n
	lw	$t0, demo_pin_algo
	sll	$t0, $t0, 6
	la	$t1, algo_table
	addu	$t0, $t0, $t1
	lw	$a2, D_NAME($t0)
st_d18n:
	li	$a0, 390
	li	$a1, 140
	li	$a3, COL_TEXT
	jal	st_text
	li	$a0, 390		# "EXP <n>" or blank
	li	$a1, 149
	la	$a2, st_blank9
	li	$a3, COL_TEXT
	jal	st_text
	li	$a0, 444
	li	$a1, 149
	la	$a2, st_blank9
	jal	st_text
	beqz	$s1, st_d_done
	li	$a0, 390
	li	$a1, 149
	la	$a2, st_explbl
	li	$a3, COL_DIM
	jal	st_text
	li	$a0, 414
	li	$a1, 149
	lw	$a2, demo_pin_exp
	li	$a3, COL_TEXT
	jal	st_numat
st_d_done:
	lw	$s1, 0($sp)
	lw	$s0, 4($sp)
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
	jr	$ra

# st_field(a0 = x, a1 = y, a2 = value, t2 = byte offset of its st_last slot):
# draw the number if it changed. Uses st_draw's s0 = st_last.
st_field:
	addu	$t3, $s0, $t2
	lw	$t4, 0($t3)
	beq	$a2, $t4, st_fd_same
	sw	$a2, 0($t3)
	li	$a3, COL_TEXT
	j	st_numat		# tail call
st_fd_same:
	jr	$ra

# st_game_layout(): rows 7-13 for the current gm_on: the round's labels and
# game controls, or the "press H" hint and the normal controls. Forces the
# game's number fields to redraw.
st_game_layout:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s1, 0($sp)
	li	$t0, -1
	sw	$t0, 56($s0)
	sw	$t0, 60($s0)
	sw	$t0, 64($s0)
	sw	$t0, 68($s0)
	lw	$t0, gm_on
	bnez	$t0, st_gl_on
	li	$a0, 260		# no round: two hint lines, normal controls
	li	$a1, 66
	la	$a2, st_hint0
	li	$a3, COL_ACCENT
	jal	st_text
	li	$a0, 260
	li	$a1, 75
	la	$a2, st_hint1
	li	$a3, COL_ACCENT
	jal	st_text
	li	$a0, 296
	li	$a1, 57
	la	$a2, st_off
	li	$a3, COL_TEXT
	jal	st_text
	la	$s1, st_ctl_normal
	j	st_gl_ctl
st_gl_on:
	li	$a0, 260		# round on: labels for score / baseline / walls
	li	$a1, 66
	la	$a2, st_blank37
	li	$a3, COL_DIM
	jal	st_text
	li	$a0, 260
	li	$a1, 75
	la	$a2, st_blank37
	jal	st_text
	li	$a0, 260
	li	$a1, 66
	la	$a2, st_g_score
	jal	st_text
	li	$a0, 380
	li	$a1, 66
	la	$a2, st_g_base
	jal	st_text
	li	$a0, 260
	li	$a1, 75
	la	$a2, st_g_left
	jal	st_text
	li	$a0, 380
	li	$a1, 75
	la	$a2, st_g_placed
	jal	st_text
	li	$a0, 296
	li	$a1, 57
	la	$a2, st_on
	li	$a3, COL_GOOD
	jal	st_text
	la	$s1, st_ctl_game
st_gl_ctl:				# five control lines, rows 9-13
	li	$a1, 84
st_gl_line:
	lw	$a2, 0($s1)
	li	$a0, 260
	li	$a3, COL_TEXT
	addiu	$sp, $sp, -4
	sw	$a1, 0($sp)
	jal	st_text
	lw	$a1, 0($sp)
	addiu	$sp, $sp, 4
	addiu	$s1, $s1, 4
	addiu	$a1, $a1, 9
	slti	$t0, $a1, 121
	bnez	$t0, st_gl_line
	lw	$s1, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_cursor_text() -> v0 = "RR,CC B" for s1 = cursor + (brush + 2) * 1024.
# B: blank (no brush), W (painting walls) or the cost digit being painted. Leaf.
st_cursor_text:
	la	$v0, st_cur
	andi	$t0, $s1, 1023
	sra	$t1, $t0, 5		# row
	li	$t3, 10
	divu	$t1, $t3
	mflo	$t4
	mfhi	$t5
	addiu	$t4, $t4, 48
	addiu	$t5, $t5, 48
	sb	$t4, 0($v0)
	sb	$t5, 1($v0)
	li	$t4, 44			# ','
	sb	$t4, 2($v0)
	andi	$t1, $t0, 31		# col
	divu	$t1, $t3
	mflo	$t4
	mfhi	$t5
	addiu	$t4, $t4, 48
	addiu	$t5, $t5, 48
	sb	$t4, 3($v0)
	sb	$t5, 4($v0)
	li	$t4, 32
	sb	$t4, 5($v0)
	sra	$t1, $s1, 10		# brush + 2
	addiu	$t1, $t1, -2
	li	$t4, 32			# ' '
	li	$t2, -2
	beq	$t1, $t2, st_ct_b
	li	$t4, 87			# 'W'
	bltz	$t1, st_ct_b
	addiu	$t4, $t1, 48		# '0'..'9'
st_ct_b:
	sb	$t4, 6($v0)
	sb	$zero, 7($v0)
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
