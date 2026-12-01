# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# game.asm: "stump the search", a demo-only game. Demo build only.
# Module rules: prefix every label with gm_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# A round: the selected algorithm first solves the maze as it is (the baseline,
# pinned to the right half). The player then gets GAME_WALLS walls to add, and
# scores the number of cells the algorithm has to expand on the new maze. The
# goal must stay reachable: a run that finds no path scores nothing.
# It's a game about worst-case inputs: Greedy and A* are fast only on friendly
# mazes, while BFS and Dijkstra do nearly all the work whatever you build.
#
# demo.asm runs the round (start, end, runs); this module owns the rules:
# the copy of the original maze, the wall budget, and the scores.

	.data
	.align 2
gm_on:		.word 0		# 1 = a round is in progress
gm_left:	.word 0		# walls the player can still place
gm_base:	.word 0		# baseline: cells expanded on the original maze
gm_last:	.word -1	# last run's score; -1 = no run yet, -2 = goal blocked
gm_best:	.word 0		# best score this round
gm_high:	.word 0		# high score: best of every round since the program started
gm_orig:	.space 4104	# the maze as the round started (terrain, start, goal)
	.text

# gm_backup(): remember the maze (terrain, start, goal) as the round starts. Leaf.
gm_backup:
	la	$t0, terrain
	la	$t1, gm_orig
	j	gm_copy

# gm_restore(): put the original maze back; stop marking player walls. Leaf.
gm_restore:
	sw	$zero, rend_mark
	la	$t0, gm_orig
	la	$t1, terrain
gm_copy:				# copy 1026 words from t0 to t1
	li	$t2, 1026
gm_cp_loop:
	lw	$t3, 0($t0)
	sw	$t3, 0($t1)
	addiu	$t0, $t0, 4
	addiu	$t1, $t1, 4
	addiu	$t2, $t2, -1
	bnez	$t2, gm_cp_loop
	jr	$ra

# gm_begin(a0 = baseline score): start the round's bookkeeping. Leaf.
gm_begin:
	sw	$a0, gm_base
	la	$t0, gm_orig		# draw the player's walls in their own color
	sw	$t0, rend_mark
	li	$t0, 1
	sw	$t0, gm_on
	li	$t0, GAME_WALLS
	sw	$t0, gm_left
	li	$t0, -1
	sw	$t0, gm_last
	sw	$zero, gm_best
	jr	$ra

# gm_toggle(a0 = cell) -> v0 = 1 if the maze changed, 0 if the move isn't allowed.
# Open cell -> wall (costs one wall from the budget); a wall the player placed
# -> back to its original cost (refunds it). Original walls, start and goal
# are off limits. Leaf.
gm_toggle:
	lw	$t0, maze_start
	beq	$a0, $t0, gm_t_no
	lw	$t0, maze_goal
	beq	$a0, $t0, gm_t_no
	sll	$t1, $a0, 2
	lw	$t2, gm_orig($t1)	# what the cell was when the round began
	bltz	$t2, gm_t_no		# an original wall: not yours to move
	lw	$t3, terrain($t1)
	bltz	$t3, gm_t_remove
	lw	$t4, gm_left
	blez	$t4, gm_t_no		# out of walls
	addiu	$t4, $t4, -1
	sw	$t4, gm_left
	li	$t5, WALL
	sw	$t5, terrain($t1)
	li	$v0, 1
	jr	$ra
gm_t_remove:
	sw	$t2, terrain($t1)	# back to its original cost
	lw	$t4, gm_left
	addiu	$t4, $t4, 1
	sw	$t4, gm_left
	li	$v0, 1
	jr	$ra
gm_t_no:
	li	$v0, 0
	jr	$ra

# gm_finished(): a run just ended during a round. Score it, keep the best,
# and log each new best to scores.csv.
gm_finished:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	lw	$t0, srch_status
	li	$t1, ST_FOUND
	bne	$t0, $t1, gm_f_blocked
	lw	$t2, srch_expanded	# score = cells the search had to expand
	sw	$t2, gm_last
	lw	$t3, gm_best
	slt	$t4, $t3, $t2
	beqz	$t4, gm_f_show
	sw	$t2, gm_best		# new best for this round: write it down
	lw	$t6, gm_high
	slt	$t7, $t6, $t2
	beqz	$t7, gm_f_log
	sw	$t2, gm_high		# and maybe a new high score
gm_f_log:
	li	$a0, GAME_WALLS
	lw	$t5, gm_left
	subu	$a0, $a0, $t5		# walls used
	move	$a1, $t2
	lw	$a2, gm_base
	jal	fio_append_score
	j	gm_f_show
gm_f_blocked:
	li	$t0, -2			# no path: doesn't count
	sw	$t0, gm_last
gm_f_show:
	jal	st_draw_game
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra
