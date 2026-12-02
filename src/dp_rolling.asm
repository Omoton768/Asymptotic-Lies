# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# dp_rolling.asm: dp.asm's right/down DP with one 32-word row of costs instead
# of the gscore table. A variant swaps it in through DP_INIT/DP_STEP and gets
# the same path and counters.
# Labels start with dprow_ (one shared namespace). The .data section must end
# in .text, or the code after the .include silently lands in the data segment.
#
# Same recurrence and tie rule as dp.asm, over the start-goal rectangle:
#     g(r, c) = w(r, c) + min(g(r-1, c), g(r, c-1))
# row[c] holds g(r-1, c) until cell (r, c) overwrites it with g(r, c), and left
# holds g(r, c-1). Walls, unreached cells and anything outside the rectangle
# are exactly INF, and costs stay far below it (at most 9 * 58).
# Never reads gscore, parent or closed, which the packed builds don't keep.

	.data
	.align 4			# 16 bytes, so the row is 8 whole cache lines
dprow_row:	.space 128		# row[0..31]
dprow_dir:	.space 1024		# per cell: 1 from above, 2 from the left
	.text

# dprow_init(): reset, check the rectangle, and set up the row above it.
# Sets srch_status = ST_NOPATH if the goal is above or left of the start or
# either end is a wall. Clobbers t0-t9.
dprow_init:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	srch_reset
	lw	$t0, maze_start
	lw	$t1, maze_goal
	sra	$t2, $t0, 5		# start row
	sra	$t3, $t1, 5		# goal row
	bgt	$t2, $t3, dprow_blocked	# goal above the start
	andi	$t2, $t0, 31		# c0
	andi	$t3, $t1, 31		# c1
	bgt	$t2, $t3, dprow_blocked	# goal left of the start
	sll	$t4, $t0, 2
	lw	$t4, terrain($t4)	# w(start)
	bltz	$t4, dprow_blocked	# start is a wall
	sll	$t5, $t1, 2
	lw	$t5, terrain($t5)
	bltz	$t5, dprow_blocked	# goal is a wall
	la	$t6, dprow_row
	sll	$t2, $t2, 2
	addu	$t2, $t2, $t6		# &row[c0]
	sll	$t3, $t3, 2
	addu	$t3, $t3, $t6		# &row[c1]
	li	$t6, INF
dprow_fill:				# row[c1] down to row[c0] = INF
	sw	$t6, 0($t3)
	addiu	$t3, $t3, -4
	bgeu	$t3, $t2, dprow_fill
	subu	$t4, $zero, $t4
	sw	$t4, 0($t2)		# row[c0] = -w(start), so g(start) comes out 0
	j	dprow_i_done
dprow_blocked:
	li	$t0, ST_NOPATH
	sw	$t0, srch_status
dprow_i_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# dprow_step(): sweep the whole rectangle in one call (dp_step does one cell),
# then walk the path back. Returns v0 = ST_FOUND or ST_NOPATH, also stored in
# srch_status. Saves s0-s1; clobbers t0-t9, a1, a2, v1.
# The trace build's TRACE_EXPAND and COUNT use v0, a0 and k0, so the sweep
# keeps nothing in those.
#   s0 cell i   s1 left   t3 &terrain[i]   t4 &row[c]   t5 INF   t6 &dprow_dir
dprow_step:
	lw	$v0, srch_status
	bnez	$v0, dprow_return	# dprow_init found no path
	addiu	$sp, $sp, -8
	sw	$s1, 4($sp)
	sw	$s0, 0($sp)
	lw	$s0, maze_start		# i = start
	lw	$t9, maze_goal
	andi	$t0, $s0, 31		# c0
	andi	$t1, $t9, 31		# c1
	subu	$a1, $t0, $t1
	addiu	$a1, $a1, 31		# a1 = 32 - width, the jump to the next row
	sll	$a2, $a1, 2		# same jump in bytes
	la	$t2, dprow_row
	sll	$t8, $t0, 2
	addu	$t8, $t8, $t2		# t8 = &row[c0]
	sll	$t7, $t1, 2
	addu	$t7, $t7, $t2
	addiu	$t7, $t7, 4		# t7 = &row[c1 + 1], where a row ends
	addiu	$t9, $t9, 1		# t9 = goal + 1, where the sweep ends
	la	$t3, terrain
	sll	$t0, $s0, 2
	addu	$t3, $t3, $t0		# t3 = &terrain[start]
	move	$t4, $t8
	li	$t5, INF
	move	$s1, $t5		# left = INF
	la	$t6, dprow_dir
	li	$v1, 0
dprow_cell:
	COUNT	(srch_pops)		# walls count too
	lw	$t0, 0($t3)		# t0 = w
	bltz	$t0, dprow_wall
	lw	$t1, 0($t4)		# up = g(r-1, c)
	slt	$t2, $s1, $t1		# 1 if left is strictly cheaper, so ties go up
	movn	$t1, $s1, $t2		# min(up, left)
	beq	$t1, $t5, dprow_next	# neither reached, both already INF
	addu	$s1, $t1, $t0		# g(r, c), the next cell's left
	sw	$s1, 0($t4)		# and the next row's up
	addiu	$t2, $t2, 1		# 1 above, 2 left
	addu	$t0, $t6, $s0
	sb	$t2, 0($t0)		# dir[i]
	addiu	$v1, $v1, 1
	TRACE_EXPAND ($s0)
dprow_next:
	addiu	$t3, $t3, 4
	addiu	$t4, $t4, 4
	addiu	$s0, $s0, 1
	bne	$t4, $t7, dprow_cell	# more columns in this row
dprow_row_end:
	beq	$s0, $t9, dprow_swept	# that was the goal's row
	addu	$s0, $s0, $a1		# next row, column c0
	addu	$t3, $t3, $a2
	move	$t4, $t8
	move	$s1, $t5		# left = INF
	j	dprow_cell
dprow_wall:				# a wall sets row[c] and left to INF
	sw	$t5, 0($t4)
	move	$s1, $t5
	addiu	$t3, $t3, 4		# same as dprow_next, saves a jump
	addiu	$t4, $t4, 4
	addiu	$s0, $s0, 1
	bne	$t4, $t7, dprow_cell
	j	dprow_row_end

# Walk back from the goal, writing parent[] for srch_print_path.
#   t0 cur   t1 start   t2 &terrain   t3 &parent   t4 moves   t7 cost
dprow_swept:
	sw	$v1, srch_expanded
	li	$v0, ST_NOPATH
	beq	$s1, $t5, dprow_set	# left = g(goal), INF if unreached
	addiu	$t0, $s0, -1		# cur = goal (i is one past it)
	lw	$t1, maze_start
	la	$t2, terrain
	la	$t3, parent
	li	$t4, 0
	li	$t7, 0
	beq	$t0, $t1, dprow_walked	# goal is the start, no moves
dprow_walk:
	addu	$t8, $t6, $t0
	lbu	$t9, 0($t8)		# dir[cur]
	addiu	$t9, $t9, -1		# 0 above, 1 left
	GUARD_LT ($t9, 2, 61)		# trace build: byte must be 1 or 2
	sll	$t8, $t0, 2
	addu	$a1, $t2, $t8
	lw	$a1, 0($a1)
	addu	$t7, $t7, $a1		# cost += w(cur)
	addiu	$t4, $t4, 1
	addu	$t8, $t3, $t8		# &parent[cur]
	addiu	$a1, $t0, -1		# cell to the left ...
	addiu	$t0, $t0, -32		# ... or the one above
	movn	$t0, $a1, $t9
	sw	$t0, 0($t8)		# parent[cur] = previous path cell
	bne	$t0, $t1, dprow_walk
dprow_walked:
	sll	$t8, $t1, 2
	addu	$t8, $t3, $t8
	li	$t9, -1
	sw	$t9, 0($t8)		# parent[start] = -1
	sw	$t4, path_len
	sw	$t7, path_cost
	li	$v0, ST_FOUND
dprow_set:
	sw	$v0, srch_status
	lw	$s0, 0($sp)
	lw	$s1, 4($sp)
	addiu	$sp, $sp, 8
dprow_return:
	jr	$ra
