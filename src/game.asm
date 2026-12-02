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
# pinned to the mini map). The player then gets GAME_WALLS walls to add. A
# run's WORK is the cells the algorithm has to expand plus GAME_STEP_PTS per
# step of the path it finds (gm_work), and its SCORE is how much more work
# that is than the baseline's: every round starts at 0, walls that make the
# search work harder push it up, walls that make it easier push it negative.
# So the player wants walls that both waste the search's effort and force a
# long detour. The goal must stay reachable: a run that finds no path doesn't
# count (BLOCKED).
# It's a game about worst-case inputs: Greedy and A* are fast only on friendly
# mazes, while BFS and Dijkstra do nearly all the work whatever you build (for
# those, the longer path is where the points are).
#
# demo.asm runs the rounds (start, end, runs); this module owns the rules:
# the copy of the original maze, the wall budget, and the scores.

	.data
	.align 2
gm_on:		.word 0		# 1 = a round is in progress
gm_left:	.word GAME_WALLS	# walls the player can still place
gm_base:	.word 0		# the baseline's work (gm_work of the run on the original maze)
gm_last:	.word GM_NONE	# last run's score (work - baseline work, can be negative),
				# or GM_NONE / GM_BLOCKED
gm_wlast:	.word -1	# last run's work; -1 = none (no run yet, or blocked)
gm_best:	.word GM_NONE	# best score this round
gm_high:	.word 0		# high score: best of every round since the program started
gm_nopath:	.word 0		# 1 = the last h found no path, so no round started
				# (the panel says so until the next restart)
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

# gm_prepare(): before a new round's baseline run: no score yet, a full set
# of walls, and no "no path" note. Leaf.
gm_prepare:
	li	$t0, GM_NONE
	sw	$t0, gm_last
	li	$t0, -1
	sw	$t0, gm_wlast
	li	$t0, GAME_WALLS
	sw	$t0, gm_left
	sw	$zero, gm_nopath
	jr	$ra

# gm_begin(a0 = the baseline's work): start the round's bookkeeping. Leaf.
gm_begin:
	sw	$a0, gm_base
	la	$t0, gm_orig		# draw the player's walls in their own color
	sw	$t0, rend_mark
	li	$t0, 1
	sw	$t0, gm_on
	li	$t0, GAME_WALLS
	sw	$t0, gm_left
	li	$t0, GM_NONE
	sw	$t0, gm_last
	sw	$t0, gm_best
	li	$t0, -1
	sw	$t0, gm_wlast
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

# gm_work() -> v0 = the work of the run that just ended: cells expanded +
# GAME_STEP_PTS per step of its path. Both numbers are on the panel
# (EXPANDED, PATH STEPS), so players can check the math. Leaf.
gm_work:
	lw	$v0, path_len
	li	$t0, GAME_STEP_PTS
	mul	$v0, $v0, $t0
	lw	$t0, srch_expanded
	addu	$v0, $v0, $t0
	jr	$ra

# gm_finished(): a run just ended during a round. Score it, keep the best,
# and log it to game_scores.csv (every run, so the file shows how much the
# player's walls changed the search's work; see results/README.md).
gm_finished:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	gm_work
	sw	$v0, fio_g_work		# logged either way
	lw	$t0, srch_status
	li	$t1, ST_FOUND
	bne	$t0, $t1, gm_f_blocked
	sw	$v0, gm_wlast
	lw	$t0, gm_base
	subu	$t2, $v0, $t0		# score = work - baseline work
	sw	$t2, gm_last
	sw	$t2, fio_g_score
	lw	$t3, gm_best
	slt	$t4, $t3, $t2
	beqz	$t4, gm_f_log
	sw	$t2, gm_best		# new best for this round
	lw	$t6, gm_high
	slt	$t7, $t6, $t2
	beqz	$t7, gm_f_log
	sw	$t2, gm_high		# and maybe a new high score
	j	gm_f_log
gm_f_blocked:
	li	$t0, GM_BLOCKED		# no path: doesn't count
	sw	$t0, gm_last
	sw	$t0, fio_g_score	# (logged with an empty score)
	li	$t0, -1
	sw	$t0, gm_wlast
gm_f_log:
	li	$t0, GAME_WALLS
	lw	$t1, gm_left
	subu	$t0, $t0, $t1
	sw	$t0, fio_g_walls	# walls used
	lw	$t0, gm_base
	sw	$t0, fio_g_bwork
	lw	$t0, demo_pin_exp	# the baseline run is the pinned one
	sw	$t0, fio_g_bexp
	lw	$t0, demo_pin_steps
	sw	$t0, fio_g_bsteps
	lw	$t0, demo_layout
	sll	$t0, $t0, 2
	lw	$t0, demo_layout_names($t0)
	sw	$t0, fio_g_maze
	jal	fio_append_score
	jal	st_draw_game
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra
