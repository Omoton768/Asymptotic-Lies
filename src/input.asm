# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# input.asm: keyboard MMIO. Demo build only.
# Module rules: prefix every label with in_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Check the ready bit (0xFFFF0000, bit 0) before reading 0xFFFF0004. Reading
# clears the bit; reading without checking returns the old key again.
# Only typed characters arrive: no arrow keys, no mouse.
#
# The demo is the stump-the-search game (game.asm). Keys (also on screen):
#   w a s d move the cursor (W A S D with Shift: 4 cells at a time)
#   x add a wall here, or take one of yours back
#   space run / pause (scores the run)   n step   r reset the run
#   + / - speed   c clear your walls (new round on the same maze)
#   1-7 new round with BFS, DFS, Dijkstra, A*, Greedy, 0-1 BFS or the DP sweep
#   l new round on the next layout   m new round on a random maze   q quit
# Letters work in either case (the panel shows them as capitals); the only
# difference is that Shift (or Caps Lock) makes w a s d jump 4 cells. While a
# round's baseline run plays, every key but q is ignored: space would pause it
# and the others would restart it.
#
# in_dispatch only decides WHAT should happen and returns an ACT_* code;
# demo.asm's main owns the run state and carries it out. Cursor moves and the
# player's walls (through game.asm's gm_toggle) are done here, then ACT_WALL
# tells main the maze changed.

	.data
in_cursor:	.word 33	# cell under the cursor (row 1, col 1)
in_kq_head:	.word 0		# typed keys waiting to be handled: a 16-byte ring
in_kq_tail:	.word 0
in_kq:		.space 16
	.text

# Why keys go through a queue: MARS 4.5's keyboard tool can deadlock. When a
# key is typed, the tool (on the GUI thread) locks itself and then waits for
# MARS's memory lock; when the program reads the receiver data register, the
# simulator holds the memory lock and then waits for the tool's lock. If a key
# is typed while an earlier one is still unread, those two can wait on each
# other forever and MARS freezes. So: never hold the memory lock for long (the
# demo waits with a clock loop instead of syscall 32, which holds it for the
# whole sleep), and pull each key out the moment it arrives (in_pump runs
# constantly while the demo waits), keeping it in in_kq until main wants it.

# in_pump(): if a key is waiting in the MMIO receiver, move it into in_kq.
# Leaf. Clobbers $t0-$t5.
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

# in_poll() -> v0 = next typed character, or -1 if none is waiting.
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

# in_dispatch(a0 = key) -> v0 = ACT_* action, v1 = argument.
in_dispatch:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	move	$s0, $a0
	li	$v1, 0
	li	$a1, 1			# cursor cells per w/a/s/d press
	addiu	$t1, $s0, -65		# 'A'..'Z' -> 'a'..'z'
	sltiu	$t1, $t1, 26
	beqz	$t1, in_cased
	addiu	$s0, $s0, 32
	li	$a1, 4			# Shift: jump 4 cells
in_cased:
	lw	$t0, demo_gbase		# baseline run playing: only q works
	beqz	$t0, in_keys
	li	$v0, ACT_QUIT
	li	$t1, 113		# 'q'
	beq	$s0, $t1, in_done
	j	in_nothing
in_keys:
	addiu	$t1, $s0, -49		# '1'..'7' -> algorithm 0..6 (new round)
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

in_move:				# a0 = offset, a1 = up to how many cells;
	lw	$t0, gm_on		# only during a round, and never onto
	beqz	$t0, in_nothing		# the wall border (stop just inside it)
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
	move	$a0, $t0		# paint the ring out of the cell we left
	jal	rend_cell_unring
	jal	in_draw_cursor
	j	in_nothing

in_wall:				# add a wall here, or take one of yours back
	lw	$t0, gm_on
	beqz	$t0, in_nothing
	lw	$a0, in_cursor
	jal	gm_toggle
	beqz	$v0, in_nothing		# not allowed (original wall, start, goal, no walls left)
	lw	$a0, in_cursor
	jal	rend_cell
	jal	in_draw_cursor
	li	$v0, ACT_WALL
in_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# in_draw_cursor(): outline the cursor cell while a round is on. Leaf
# (tail-jumps into rend_draw_frame).
in_draw_cursor:
	lw	$t0, gm_on
	beqz	$t0, in_dc_off
	lw	$a0, in_cursor
	li	$a1, COL_CURSOR
	j	rend_draw_frame
in_dc_off:
	jr	$ra
