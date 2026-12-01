# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# stats.asm: live stats as text in the MMIO display. Demo build only.
# Module rules: prefix every label with st_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Char 12 clears the display. Char 7 moves the cursor (X in bits 20-31,
# Y in bits 8-19). Check transmitter ready (0xFFFF0008) before every write.
# number-to-ASCII, put_str_at, draw_stats (changed fields only).
#
# MARS sizes the text grid from the display window when the first char 7
# arrives, so enlarge the tool window BEFORE you press Run (about 88 x 11).
#
# Layout mirrors the bitmap: the left column describes the live run in the
# left half of the display, the right column the run pinned to the right half.
# If the display isn't connected the ready bit never comes on; st_putc then
# gives up after a while and stays quiet, so the demo still runs without it.
#
# Each field has a "last drawn" value; st_draw only rewrites fields whose
# value changed, because every character costs a transmitter round trip.

	.data
st_off:		.word 0			# 1 = display not connected, stop trying
st_last:	.word -1, -1, -1, -1, -1, -1, -1, -1, -1, -1	# last value drawn per field
st_num:		.space 12		# number-to-text scratch
st_l0:		.asciiz "Algorithm:            Moves:"
st_l1:		.asciiz "Status:               Speed:"
st_l2:		.asciiz "Expanded:             Frontier:"
st_l3:		.asciiz "Peak:                 Steps:"
st_l4:		.asciiz "Cost:                 Edit:"
st_r0:		.asciiz "| Right half:"
st_r1:		.asciiz "| Status:"
st_r2:		.asciiz "| Expanded:"
st_r3:		.asciiz "| Peak:"
st_r4:		.asciiz "| Steps:"
st_r5:		.asciiz "| Cost:"
st_h0:		.asciiz "1-7 BFS DFS Dijkstra A* Greedy 0-1BFS DP   space run/pause   n step   r reset"
st_h1:		.asciiz "+/- speed   t moves   v pin to right half   c clear   g weights   m maze"
st_h2:		.asciiz "L load   S save   W log to results.csv   h stump-the-search game   q quit"
st_h3:		.asciiz "e edit: wasd move  x wall  0-9 cost  b start  g goal  p paint walls  o paint open"
st_p_none:	.asciiz "press v"
# game row (row 6). Number slots: placed x=26, left x=39, baseline x=56, last x=69, best x=82
st_g_label:	.asciiz "Stump the search!  placed:        left:        baseline:        last:        best:      "
st_g_blank:	.asciiz "                                                                                        "
st_g_blocked:	.asciiz "blocked"
st_p0:		.asciiz "partial  "
st_p1:		.asciiz "found    "
st_p2:		.asciiz "no path  "
st_m0:		.asciiz "4-way     "
st_m1:		.asciiz "right+down"
st_s0:		.asciiz "ready    "
st_s1:		.asciiz "running  "
st_s2:		.asciiz "paused   "
st_s3:		.asciiz "found    "
st_s4:		.asciiz "no path  "
st_off_s:	.asciiz "off       "
st_blank9:	.asciiz "         "
st_blank20:	.asciiz "                    "
	.align 2
st_status_tab:	.word st_s0, st_s1, st_s2, st_s3, st_s4
st_pin_tab:	.word st_p0, st_p1, st_p2
# static text: (string, x, y) triples, 0-terminated
st_static:	.word st_l0, 0, 0,  st_l1, 0, 1,  st_l2, 0, 2,  st_l3, 0, 3,  st_l4, 0, 4
		.word st_r0, 44, 0, st_r1, 44, 1, st_r2, 44, 2, st_r3, 44, 3, st_r4, 44, 4, st_r5, 44, 5
		.word st_h0, 0, 7,  st_h1, 0, 8,  st_h2, 0, 9,  st_h3, 0, 10, 0
	.text

# st_putc(a0 = word): send one character, or a cursor move. Leaf.
st_putc:
	lw	$t0, st_off
	bnez	$t0, st_pc_done
	lui	$t1, MMIO_HI
	li	$t2, 20000		# patience before deciding nothing is connected
st_pc_wait:
	lw	$t3, 8($t1)		# transmitter control: ready bit
	andi	$t3, $t3, 1
	bnez	$t3, st_pc_send
	addiu	$t2, $t2, -1
	bnez	$t2, st_pc_wait
	li	$t3, 1
	sw	$t3, st_off
	jr	$ra
st_pc_send:
	sw	$a0, 12($t1)		# transmitter data
st_pc_done:
	jr	$ra

# st_goto(a0 = x, a1 = y): move the display cursor.
st_goto:
	sll	$a0, $a0, 20
	sll	$a1, $a1, 8
	or	$a0, $a0, $a1
	ori	$a0, $a0, 7
	j	st_putc			# tail call

# st_puts(a0 = string).
st_puts:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	move	$s0, $a0
st_ps_loop:
	lbu	$a0, 0($s0)
	beqz	$a0, st_ps_done
	jal	st_putc
	addiu	$s0, $s0, 1
	j	st_ps_loop
st_ps_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_put_str_at(a0 = x, a1 = y, a2 = string).
st_put_str_at:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$a2, 0($sp)
	jal	st_goto
	lw	$a0, 0($sp)
	jal	st_puts
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_put_num_at(a0 = x, a1 = y, a2 = value >= 0): right-aligned in 6 columns.
st_put_num_at:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$a2, 0($sp)
	jal	st_goto
	lw	$a0, 0($sp)
	jal	st_itoa6
	move	$a0, $v0
	jal	st_puts
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_itoa6(a0 = value >= 0) -> v0 = 6-char right-aligned string in st_num. Leaf.
st_itoa6:
	la	$t0, st_num
	li	$t1, 32			# fill with spaces
	sb	$t1, 0($t0)
	sb	$t1, 1($t0)
	sb	$t1, 2($t0)
	sb	$t1, 3($t0)
	sb	$t1, 4($t0)
	sb	$zero, 6($t0)
	addiu	$t2, $t0, 5		# write digits from the right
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

# st_full(): clear the display, write the labels and help, then all fields.
st_full:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$a0, 12			# clear screen
	jal	st_putc
	la	$s0, st_static
st_f_loop:
	lw	$a2, 0($s0)
	beqz	$a2, st_f_fields
	lw	$a0, 4($s0)
	lw	$a1, 8($s0)
	jal	st_put_str_at
	addiu	$s0, $s0, 12
	j	st_f_loop
st_f_fields:
	li	$t0, -1			# forget what was drawn: redraw every field
	la	$t1, st_last
	li	$t2, 10
st_f_forget:
	sw	$t0, 0($t1)
	addiu	$t1, $t1, 4
	addiu	$t2, $t2, -1
	bnez	$t2, st_f_forget
	jal	st_draw
	jal	st_draw_pin
	jal	st_draw_game
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_draw_pin(): the right column: the run pinned to the right half. Called
# when a run is pinned or unpinned; it overwrites every field, so it never
# needs a full-screen clear.
st_draw_pin:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$a0, 58			# name and move set: blank first
	li	$a1, 0
	la	$a2, st_blank20
	jal	st_put_str_at
	lw	$t0, demo_pin_valid
	bnez	$t0, st_dp_have
	li	$s0, 1			# nothing pinned: blank rows 1-5 ...
st_dp_blank:
	li	$a0, 58
	move	$a1, $s0
	la	$a2, st_blank9
	jal	st_put_str_at
	addiu	$s0, $s0, 1
	slti	$t0, $s0, 6
	bnez	$t0, st_dp_blank
	li	$a0, 58			# ... and say how to pin
	li	$a1, 0
	la	$a2, st_p_none
	jal	st_put_str_at
	j	st_dp_done
st_dp_have:
	lw	$t0, demo_pin_algo	# name, from that algorithm's algo_table row
	sll	$t0, $t0, 6
	la	$t1, algo_table
	addu	$t0, $t0, $t1
	lw	$a2, D_NAME($t0)
	li	$a0, 58
	li	$a1, 0
	jal	st_put_str_at
	la	$a2, st_m0		# move set
	lw	$t0, demo_pin_moves
	beqz	$t0, st_dp_moves
	la	$a2, st_m1
st_dp_moves:
	li	$a0, 68
	li	$a1, 0
	jal	st_put_str_at
	lw	$t0, demo_pin_status	# status when pinned
	sll	$t0, $t0, 2
	lw	$a2, st_pin_tab($t0)
	li	$a0, 58
	li	$a1, 1
	jal	st_put_str_at
	li	$a0, 58
	li	$a1, 2
	lw	$a2, demo_pin_exp
	jal	st_put_num_at
	li	$a0, 58
	li	$a1, 3
	lw	$a2, demo_pin_peak
	jal	st_put_num_at
	li	$a0, 58
	li	$a1, 4
	lw	$a2, demo_pin_steps
	jal	st_put_num_at
	li	$a0, 58
	li	$a1, 5
	lw	$a2, demo_pin_cost
	jal	st_put_num_at
st_dp_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_draw_game(): row 6, the stump-the-search scoreboard (blank when no
# round is on). Called by st_full and whenever a game number changes.
st_draw_game:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	li	$a0, 0
	li	$a1, 6
	la	$a2, st_g_blank
	lw	$t0, gm_on
	beqz	$t0, st_g_text
	la	$a2, st_g_label
st_g_text:
	jal	st_put_str_at
	lw	$t0, gm_on
	beqz	$t0, st_g_done
	li	$a0, 26			# placed = walls you could take back
	li	$a1, 6
	li	$a2, GAME_WALLS
	lw	$t0, gm_left
	subu	$a2, $a2, $t0
	jal	st_put_num_at
	li	$a0, 39			# left = walls you can still add
	li	$a1, 6
	lw	$a2, gm_left
	jal	st_put_num_at
	li	$a0, 56
	li	$a1, 6
	lw	$a2, gm_base
	jal	st_put_num_at
	lw	$t0, gm_last
	li	$t1, -2
	beq	$t0, $t1, st_g_blocked_
	bltz	$t0, st_g_best		# no run yet: leave blank
	li	$a0, 69
	li	$a1, 6
	move	$a2, $t0
	jal	st_put_num_at
	j	st_g_best
st_g_blocked_:
	li	$a0, 69
	li	$a1, 6
	la	$a2, st_g_blocked
	jal	st_put_str_at
st_g_best:
	li	$a0, 82
	li	$a1, 6
	lw	$a2, gm_best
	jal	st_put_num_at
st_g_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# st_draw(): rewrite the fields whose value changed since the last draw.
# Field values: 0 algorithm, 1 moves, 2 status, 3 steps/frame, 4 expanded,
# 5 frontier now, 6 peak, 7 path steps, 8 path cost,
# 9 edit: cursor + (brush + 2) * 1024, or -2 when edit mode is off.
st_draw:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	la	$s0, st_last

	lw	$t0, srch_algo		# 0: algorithm name
	lw	$t1, 0($s0)
	beq	$t0, $t1, st_d1
	sw	$t0, 0($s0)
	li	$a0, 11
	li	$a1, 0
	la	$a2, st_blank9
	jal	st_put_str_at
	jal	srch_desc
	lw	$a2, D_NAME($v0)
	li	$a0, 11
	li	$a1, 0
	jal	st_put_str_at
st_d1:
	lw	$t0, srch_moves		# 1: move set (DP is always right+down)
	lw	$t2, srch_algo
	li	$t3, A_DP
	bne	$t2, $t3, st_d1b
	li	$t0, 1
st_d1b:
	lw	$t1, 4($s0)
	beq	$t0, $t1, st_d2
	sw	$t0, 4($s0)
	la	$a2, st_m0
	beqz	$t0, st_d1c
	la	$a2, st_m1
st_d1c:
	li	$a0, 32
	li	$a1, 0
	jal	st_put_str_at
st_d2:
	jal	st_status_code		# 2: status
	lw	$t1, 8($s0)
	beq	$v0, $t1, st_d3
	sw	$v0, 8($s0)
	sll	$t0, $v0, 2
	lw	$a2, st_status_tab($t0)
	li	$a0, 11
	li	$a1, 1
	jal	st_put_str_at
st_d3:
	lw	$t0, demo_speed		# 3: steps per frame
	li	$t1, 1
	sllv	$a2, $t1, $t0
	li	$a0, 32
	li	$a1, 1
	li	$t2, 12
	jal	st_field
	lw	$a2, srch_expanded	# 4
	li	$a0, 11
	li	$a1, 2
	li	$t2, 16
	jal	st_field
	lw	$a2, srch_frcount	# 5
	li	$a0, 32
	li	$a1, 2
	li	$t2, 20
	jal	st_field
	lw	$a2, srch_frmax		# 6
	li	$a0, 11
	li	$a1, 3
	li	$t2, 24
	jal	st_field
	lw	$a2, path_len		# 7
	li	$a0, 32
	li	$a1, 3
	li	$t2, 28
	jal	st_field
	lw	$a2, path_cost		# 8
	li	$a0, 11
	li	$a1, 4
	li	$t2, 32
	jal	st_field

	lw	$t0, in_cursor		# 9: edit cursor "row,col brush" or "off"
	lw	$t2, in_brush
	addiu	$t2, $t2, 2
	sll	$t2, $t2, 10
	addu	$t0, $t0, $t2
	lw	$t1, in_edit
	bnez	$t1, st_d9
	li	$t0, -2
st_d9:
	lw	$t1, 36($s0)
	beq	$t0, $t1, st_d_done
	sw	$t0, 36($s0)
	li	$a0, 32
	li	$a1, 4
	la	$a2, st_off_s
	jal	st_put_str_at
	lw	$t0, 36($s0)
	bltz	$t0, st_d_done
	li	$a0, 32
	li	$a1, 4
	jal	st_goto
	lw	$t0, 36($s0)		# row: last 2 chars of the padded number
	andi	$t0, $t0, 1023
	sra	$a0, $t0, 5
	jal	st_itoa6
	addiu	$a0, $v0, 4
	jal	st_puts
	li	$a0, 44			# ','
	jal	st_putc
	lw	$t0, 36($s0)		# col
	andi	$a0, $t0, 31
	jal	st_itoa6
	addiu	$a0, $v0, 4
	jal	st_puts
	li	$a0, 32			# ' '
	jal	st_putc
	lw	$t0, 36($s0)		# brush: blank, W (walls) or the cost digit
	sra	$t0, $t0, 10
	addiu	$t0, $t0, -2
	li	$a0, 32
	li	$t1, -2
	beq	$t0, $t1, st_d_brush
	li	$a0, 87			# 'W'
	bltz	$t0, st_d_brush
	addiu	$a0, $t0, 48		# '0'..'9'
st_d_brush:
	jal	st_putc
st_d_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# st_field(a0 = x, a1 = y, a2 = value, t2 = byte offset of its st_last slot):
# draw the number if it changed. Uses the caller's s0 = st_last.
st_field:
	addu	$t3, $s0, $t2
	lw	$t4, 0($t3)
	beq	$a2, $t4, st_fd_same
	sw	$a2, 0($t3)
	j	st_put_num_at		# tail call
st_fd_same:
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
