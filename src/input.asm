# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# input.asm: keyboard input for the demo build (MMIO key queue, key bindings
# and the grid cursor).

	.data
in_cursor:	.word 33	# cell under the cursor (row 1, col 1)
# in_kq: ring of keys typed but not yet handled, in_kq[head..tail-1] mod 16.
# head == tail means empty, so it holds at most 15 keys.
in_kq_head:	.word 0
in_kq_tail:	.word 0
in_kq:		.space 16
	.text		# without it, code included after this file lands in .data

# MARS 4.5 can deadlock if a key is typed while an earlier one is still unread
# (the keyboard tool and the simulator take two locks in opposite order). So
# the demo calls in_pump constantly, moving each key into in_kq as it arrives.

# in_pump(): if a key is waiting in the MMIO receiver, move it into in_kq.
# Leaf; clobbers $t0-$t5.
in_pump:
	lui	$t0, MMIO_HI
	lw	$t1, 0($t0)		# receiver control: ready bit
	andi	$t1, $t1, 1
	beqz	$t1, in_pump_done
	lw	$t2, 4($t0)		# receiver data; reading clears the ready bit
	andi	$t2, $t2, 0xFF
	lw	$t3, in_kq_tail
	addiu	$t4, $t3, 1
	andi	$t4, $t4, 15
	lw	$t5, in_kq_head
	beq	$t4, $t5, in_pump_done	# queue full: drop the key
	sb	$t2, in_kq($t3)
	sw	$t4, in_kq_tail
in_pump_done:
	jr	$ra

# in_poll(): returns v0 = the next typed key, or -1 if none; clobbers $t0-$t5.
in_poll:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	in_pump
	lw	$t0, in_kq_head
	lw	$t1, in_kq_tail
	li	$v0, -1
	beq	$t0, $t1, in_poll_done
	lbu	$v0, in_kq($t0)
	addiu	$t0, $t0, 1
	andi	$t0, $t0, 15
	sw	$t0, in_kq_head
in_poll_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# in_dispatch(a0 = key): returns v0 = ACT_* action, v1 = its argument. Moves the
# cursor and toggles walls itself. Clobbers $a0, $a1 and the $t registers.
in_dispatch:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	move	$s0, $a0
	li	$v1, 0
	li	$a1, 1			# cursor cells per w/a/s/d press
	addiu	$t1, $s0, -65		# capital letter: make it lowercase
	sltiu	$t1, $t1, 26
	beqz	$t1, in_cased
	addiu	$s0, $s0, 32
	li	$a1, 4			# Shift (or Caps Lock): jump 4 cells
in_cased:
	lw	$t0, demo_gbase		# while the baseline run plays, only q
	beqz	$t0, in_keys		# works (other keys would pause or restart it)
	li	$v0, ACT_QUIT
	li	$t1, 113		# 'q'
	beq	$s0, $t1, in_done
	j	in_nothing
in_keys:
	addiu	$t1, $s0, -49		# '1'..'7': new round with algorithm 0..6
	sltiu	$t2, $t1, NALGOS
	beqz	$t2, in_letters
	move	$v1, $t1
	li	$v0, ACT_ALGO
	j	in_done
in_letters:
	li	$a0, -32
	li	$t1, 119		# 'w'
	beq	$s0, $t1, in_move
	li	$a0, 32
	li	$t1, 115		# 's'
	beq	$s0, $t1, in_move
	li	$a0, -1
	li	$t1, 97			# 'a'
	beq	$s0, $t1, in_move
	li	$a0, 1
	li	$t1, 100		# 'd'
	beq	$s0, $t1, in_move
	li	$t1, 120		# 'x'
	beq	$s0, $t1, in_wall
	li	$v0, ACT_RUN
	li	$t1, 32			# space
	beq	$s0, $t1, in_done
	li	$v0, ACT_STEP
	li	$t1, 110		# 'n'
	beq	$s0, $t1, in_done
	li	$v0, ACT_RESET
	li	$t1, 114		# 'r'
	beq	$s0, $t1, in_done
	li	$v0, ACT_FASTER
	li	$t1, 43			# '+'
	beq	$s0, $t1, in_done
	li	$t1, 61			# '=' (same key, no shift)
	beq	$s0, $t1, in_done
	li	$v0, ACT_SLOWER
	li	$t1, 45			# '-'
	beq	$s0, $t1, in_done
	li	$v0, ACT_CLEARWALLS
	li	$t1, 99			# 'c'
	beq	$s0, $t1, in_done
	li	$v0, ACT_NEXTMAZE
	li	$t1, 108		# 'l'
	beq	$s0, $t1, in_done
	li	$v0, ACT_RANDMAZE
	li	$t1, 109		# 'm'
	beq	$s0, $t1, in_done
	li	$v0, ACT_QUIT
	li	$t1, 113		# 'q'
	beq	$s0, $t1, in_done
in_nothing:
	li	$v0, ACT_NONE
	j	in_done

in_move:				# a0 = offset, a1 = most cells to move;
	lw	$t0, gm_on		# only during a round, and never onto the border
	beqz	$t0, in_nothing
	lw	$t0, in_cursor
	move	$t1, $t0
in_mv_step:
	addu	$t3, $t1, $a0
	sra	$t2, $t3, 5		# row 1..30
	addiu	$t2, $t2, -1
	sltiu	$t2, $t2, 30
	beqz	$t2, in_mv_stop
	andi	$t2, $t3, 31		# col 1..30
	addiu	$t2, $t2, -1
	sltiu	$t2, $t2, 30
	beqz	$t2, in_mv_stop
	move	$t1, $t3
	addiu	$a1, $a1, -1
	bnez	$a1, in_mv_step
in_mv_stop:
	beq	$t1, $t0, in_nothing	# already at the border
	sw	$t1, in_cursor
	move	$a0, $t0		# erase the cursor ring from the cell we left
	jal	rend_cell_unring
	jal	in_draw_cursor
	j	in_nothing

in_wall:				# add a wall here, or take one of yours back
	lw	$t0, gm_on
	beqz	$t0, in_nothing
	lw	$a0, in_cursor
	jal	gm_toggle
	beqz	$v0, in_nothing
	lw	$a0, in_cursor
	jal	rend_cell
	jal	in_draw_cursor
	li	$v0, ACT_WALL
in_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# in_draw_cursor(): outline the cursor cell if a round is on. Leaf (tail-jumps
# into rend_draw_frame); clobbers $t0-$t2, $a0, $a1.
in_draw_cursor:
	lw	$t0, gm_on
	beqz	$t0, in_dc_off
	lw	$a0, in_cursor
	li	$a1, COL_CURSOR
	j	rend_draw_frame
in_dc_off:
	jr	$ra
