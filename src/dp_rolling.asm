# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# dp_rolling.asm: the right/down DP sweep with ONE row of costs instead of the
# 4 KB gscore table. Drop-in replacement for dp.asm's dp_init / dp_step (a
# variant picks it through DP_INIT / DP_STEP): the same cells in the same
# order, the same path and the same counters.
# Module rules: prefix every label with dprow_ (all included files share one
# label namespace). This file's .data section ends in .text, or the code after
# its .include would land in the data segment with no error.
#
# Same recurrence and tie rule as dp.asm, over the start-goal rectangle (rows
# r0..r1, columns c0..c1) in row-major order:
#     g(r, c) = w(r, c) + min(g(r-1, c), g(r, c-1))
# with left used only if it is strictly cheaper than up. A row needs only the
# row above it, so one 32-word row holds everything the sweep still needs:
#
#   row[c]   for c0 <= c <= c1: g(r, c) once column c of row r is done,
#            g(r-1, c) until then
#   left     g(r, c-1), in a register
#
# Reading row[c] gives up; writing g(r, c) over it gives the next row its up.
# Everything outside the rectangle is INF, as in dp.asm (its sweep only writes
# gscore inside the rectangle): before the first row, row[c0..c1] = INF, and
# left = INF at the start of every row.
#
# The start needs no special case. dprow_init puts -w(start) in row[c0], a
# virtual cell above the start. The start's left is INF, so its min is
# -w(start) and g(start) = -w(start) + w(start) = 0. So every rectangle cell
# goes through the loop at dprow_cell exactly once, as every cell goes through
# dp.asm's dp_cell once.
#
# INF stays exact: a wall or an unreached cell holds exactly INF, never INF
# plus a weight. A reached cell holds at most 9 * 58 (58 moves, (1,1) to
# (30,30), is the longest right/down path inside the wall border), far below
# INF. So min(up, left) is INF exactly when neither neighbor was reached, and
# one beq tells them apart.
#
# The path. The row forgets every earlier row, so each reached cell records
# where its min came from: dprow_dir[cell] = 1 from above, 2 from the left.
# (The start's byte is written too, from its virtual cell; nothing reads it.)
# After the sweep the walk back from the goal follows those bytes, counts the
# moves, adds up the weights of the cells it entered, and writes parent[] for
# every path cell so srch_print_path can print the path in the trace build.
# That is the only write to parent[]. gscore, parent and closed are never
# read: the packed builds don't keep them.
#
# dprow_step runs the whole sweep in one call, not one cell per call like
# dp_step. Cost in the measured builds: 8 instructions per wall, 10 per
# unreached cell, 16 per reached cell, 6 more to move to the next row (7 if
# the row ended on a wall), and 14 per step of the walk back.

	.data
	.align 4			# 16-byte cache line boundary: the row is 8 whole lines
dprow_row:	.space 128		# the rolling row, row[0..31] (see above)
dprow_dir:	.space 1024		# one byte per cell: 1 from above, 2 from the left
	.text

# dprow_init(): reset (wall border, counters), check the rectangle, and set up
# the row above it. No path if the goal is above or left of the start, or the
# start or the goal is a wall: then srch_status = ST_NOPATH, and dprow_step
# only reports it.
dprow_init:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	srch_reset		# wall border, counters 0, status ST_RUNNING
	lw	$t0, maze_start
	lw	$t1, maze_goal
	sra	$t2, $t0, 5		# start row
	sra	$t3, $t1, 5		# goal row
	bgt	$t2, $t3, dprow_blocked	# goal above the start: unreachable moving down
	andi	$t2, $t0, 31		# t2 = c0
	andi	$t3, $t1, 31		# t3 = c1
	bgt	$t2, $t3, dprow_blocked	# goal left of the start: unreachable moving right
	sll	$t4, $t0, 2
	lw	$t4, terrain($t4)	# t4 = w(start)
	bltz	$t4, dprow_blocked	# the start is a wall
	sll	$t5, $t1, 2
	lw	$t5, terrain($t5)
	bltz	$t5, dprow_blocked	# the goal is a wall
	la	$t6, dprow_row
	sll	$t2, $t2, 2
	addu	$t2, $t2, $t6		# t2 = &row[c0]
	sll	$t3, $t3, 2
	addu	$t3, $t3, $t6		# t3 = &row[c1]
	li	$t6, INF
dprow_fill:				# row[c1] down to row[c0] = INF: row r0 - 1 is
	sw	$t6, 0($t3)		# outside the rectangle, so none of it is reached
	addiu	$t3, $t3, -4
	bgeu	$t3, $t2, dprow_fill
	subu	$t4, $zero, $t4
	sw	$t4, 0($t2)		# row[c0] = -w(start): the virtual cell above the start
	j	dprow_i_done
dprow_blocked:
	li	$t0, ST_NOPATH
	sw	$t0, srch_status
dprow_i_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# dprow_step(): sweep the rectangle, then walk the path back.
# -> v0 = ST_FOUND or ST_NOPATH (also stored in srch_status).
# A leaf. In the trace build TRACE_EXPAND overwrites $v0 and $a0 and COUNT
# uses $k0, so the sweep keeps nothing in those. Registers in the sweep:
#   s0  i, the cell (row-major)         s1  left = g(r, c-1)
#   t3  &terrain[i]                     t4  &row[c], c = i's column
#   t5  INF                             t6  &dprow_dir
#   t7  &row[c1 + 1]: a row ends here   t8  &row[c0]: a row starts here
#   t9  goal + 1: i after the last cell
#   a1  32 - width: i from one past c1 to the next row's c0    a2  4 * a1
#   v1  cells reached (srch_expanded)
#   t0  w, then &dir[i]    t1  up, then the min    t2  1 if left is cheaper
dprow_step:
	lw	$v0, srch_status
	bnez	$v0, dprow_return	# dprow_init found no path: report it again
	addiu	$sp, $sp, -8
	sw	$s1, 4($sp)
	sw	$s0, 0($sp)
	lw	$s0, maze_start		# i = the start: the rectangle's first cell
	lw	$t9, maze_goal
	andi	$t0, $s0, 31		# c0
	andi	$t1, $t9, 31		# c1
	subu	$a1, $t0, $t1
	addiu	$a1, $a1, 31		# a1 = 32 - width = 31 - (c1 - c0)
	sll	$a2, $a1, 2		# a2 = the same step in bytes of terrain
	la	$t2, dprow_row
	sll	$t8, $t0, 2
	addu	$t8, $t8, $t2		# t8 = &row[c0]
	sll	$t7, $t1, 2
	addu	$t7, $t7, $t2
	addiu	$t7, $t7, 4		# t7 = &row[c1 + 1]
	addiu	$t9, $t9, 1		# t9 = goal + 1
	la	$t3, terrain
	sll	$t0, $s0, 2
	addu	$t3, $t3, $t0		# t3 = &terrain[start]
	move	$t4, $t8		# t4 = &row[c0]
	li	$t5, INF
	move	$s1, $t5		# left = INF: column c0 - 1 is outside the rectangle
	la	$t6, dprow_dir
	li	$v1, 0
dprow_cell:
	COUNT	(srch_pops)		# one rectangle cell swept, walls included
	lw	$t0, 0($t3)		# t0 = w
	bltz	$t0, dprow_wall
	lw	$t1, 0($t4)		# t1 = up = g(r-1, c)
	slt	$t2, $s1, $t1		# t2 = 1 if left is strictly cheaper (a tie goes up)
	movn	$t1, $s1, $t2		# t1 = min(up, left), no branch
	beq	$t1, $t5, dprow_next	# neither reached: row[c] and left are INF already
	addu	$s1, $t1, $t0		# g(r, c) = min + w: the next cell's left ...
	sw	$s1, 0($t4)		# ... and, in row[c], the next row's up
	addiu	$t2, $t2, 1		# 1 = from above, 2 = from the left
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
	addu	$s0, $s0, $a1		# the next row, column c0
	addu	$t3, $t3, $a2
	move	$t4, $t8
	move	$s1, $t5		# left = INF: column c0 - 1 again
	j	dprow_cell
dprow_wall:				# a wall stays INF, so row[c] and left become INF
	sw	$t5, 0($t4)
	move	$s1, $t5
	addiu	$t3, $t3, 4		# dprow_next again, so a wall needs no jump back
	addiu	$t4, $t4, 4
	addiu	$s0, $s0, 1
	bne	$t4, $t7, dprow_cell
	j	dprow_row_end

# The sweep ended on the goal, so left = g(goal), or INF if it was never
# reached. The walk back starts at the goal; every cell on it was reached in
# this sweep (its min came from a reached neighbor), so its dir byte is 1 or 2.
#   t0  cur    t1  the start    t2  &terrain    t3  &parent
#   t4  moves  t7  cost
dprow_swept:
	sw	$v1, srch_expanded
	li	$v0, ST_NOPATH
	beq	$s1, $t5, dprow_set	# the goal was never reached
	addiu	$t0, $s0, -1		# cur = the goal (i stopped one past it)
	lw	$t1, maze_start
	la	$t2, terrain
	la	$t3, parent
	li	$t4, 0
	li	$t7, 0
	beq	$t0, $t1, dprow_walked	# the goal is the start: no moves
dprow_walk:
	addu	$t8, $t6, $t0
	lbu	$t9, 0($t8)		# dir[cur]: 1 came from above, 2 from the left
	addiu	$t9, $t9, -1		# 0 above, 1 left
	GUARD_LT ($t9, 2, 61)		# trace build: cur was reached, so its byte is 1 or 2
	sll	$t8, $t0, 2		# t8 = 4 * cur
	addu	$a1, $t2, $t8
	lw	$a1, 0($a1)
	addu	$t7, $t7, $a1		# entering cur cost w(cur)
	addiu	$t4, $t4, 1
	addu	$t8, $t3, $t8		# t8 = &parent[cur]
	addiu	$a1, $t0, -1		# the cell to the left ...
	addiu	$t0, $t0, -32		# ... or the one above
	movn	$t0, $a1, $t9
	sw	$t0, 0($t8)		# parent[cur] = the cell before it on the path
	bne	$t0, $t1, dprow_walk
dprow_walked:
	sll	$t8, $t1, 2
	addu	$t8, $t3, $t8
	li	$t9, -1
	sw	$t9, 0($t8)		# parent[start] = -1: the path starts here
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
