# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# dp.asm: right/down DP sweep. Outside the search core; shares only the arrays and drawing.
# Module rules: prefix every label with dp_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# When you may only move right or down, every path into cell (r, c) comes from
# (r-1, c) or (r, c-1). So in row-major order both are finished before we
# reach (r, c), and
#     g(r, c) = weight(r, c) + min(g(r-1, c), g(r, c-1))
# One pass over the start->goal rectangle, no frontier, no priority queue, and
# memory is read in order. Right/down Dijkstra (srch_moves = 1) must get the
# same cost; that is the head-to-head.
# Ties: left is used only if strictly cheaper than up (Python does the same).
#
# dp_step does one cell per call, like search_step does one expansion, so the
# demo can animate it and the measure loop pays the same per-step overhead.
# State lives in data.asm: dp_cur, dp_c0, dp_c1.

	.text

# dp_init(): reset arrays, check the rectangle, g(start) = 0.
dp_init:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	srch_reset
	lw	$t0, maze_start
	lw	$t1, maze_goal
	sra	$t2, $t0, 5		# start row
	sra	$t3, $t1, 5		# goal row
	bgt	$t2, $t3, dp_blocked	# goal above start: unreachable moving down
	andi	$t2, $t0, 31		# start col
	andi	$t3, $t1, 31		# goal col
	bgt	$t2, $t3, dp_blocked	# goal left of start: unreachable moving right
	sw	$t2, dp_c0
	sw	$t3, dp_c1
	sll	$t4, $t0, 2
	lw	$t5, terrain($t4)
	bltz	$t5, dp_blocked
	sll	$t6, $t1, 2
	lw	$t5, terrain($t6)
	bltz	$t5, dp_blocked
	sw	$zero, gscore($t4)	# g(start) = 0
	sw	$t0, dp_cur
	j	dp_init_done
dp_blocked:
	li	$t0, ST_NOPATH
	sw	$t0, srch_status
dp_init_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# dp_step(): compute one cell. -> v0 = ST_RUNNING / ST_FOUND / ST_NOPATH.
dp_step:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	lw	$v0, srch_status
	bnez	$v0, dp_return
dp_cell:
	lw	$s0, dp_cur
	COUNT	(srch_pops)		# one cell of the rectangle swept
	sll	$t0, $s0, 2
	lw	$t1, terrain($t0)
	bltz	$t1, dp_advance		# wall: stays INF
	lw	$t2, maze_start
	beq	$s0, $t2, dp_done_cell	# start: g is already 0
	addiu	$t3, $t0, -128
	lw	$t4, gscore($t3)	# t4 = g(up)
	addiu	$t3, $t0, -4
	lw	$t5, gscore($t3)	# t5 = g(left)
	addiu	$t6, $s0, -32		# parent if we come from above
	slt	$t7, $t5, $t4
	beqz	$t7, dp_pick
	move	$t4, $t5		# left is strictly cheaper
	addiu	$t6, $s0, -1
dp_pick:
	li	$t7, INF
	bge	$t4, $t7, dp_advance	# neither neighbor reachable
	addu	$t4, $t4, $t1
	sw	$t4, gscore($t0)
	sw	$t6, parent($t0)
dp_done_cell:
	li	$t1, 1
	sb	$t1, closed($s0)
	lw	$t1, srch_expanded
	addiu	$t1, $t1, 1
	sw	$t1, srch_expanded
	TRACE_EXPAND ($s0)
	DRAW_STATE ($s0)
dp_advance:
	lw	$t0, maze_goal
	beq	$s0, $t0, dp_finish	# the goal is the last cell of the rectangle
	andi	$t1, $s0, 31
	lw	$t2, dp_c1
	bne	$t1, $t2, dp_right
	lw	$t3, dp_c0		# end of a row: wrap to the next row's first column
	subu	$t2, $t2, $t3
	addiu	$s0, $s0, 32
	subu	$s0, $s0, $t2
	j	dp_store
dp_right:
	addiu	$s0, $s0, 1
dp_store:
	sw	$s0, dp_cur
	STEP_LOOP (dp_cell)		# batched build only: next cell, no return
	li	$v0, ST_RUNNING
	j	dp_return
dp_finish:
	sll	$t0, $s0, 2
	lw	$t1, gscore($t0)
	li	$t2, INF
	beq	$t1, $t2, dp_none
	jal	srch_build_path
	li	$v0, ST_FOUND
	j	dp_set
dp_none:
	li	$v0, ST_NOPATH
dp_set:
	sw	$v0, srch_status
dp_return:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra
