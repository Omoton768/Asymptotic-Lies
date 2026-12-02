# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# search.asm: search_init, search_step, path reconstruction.
# Module rules: prefix every label with srch_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
# (Exceptions to the prefix, kept from the plan: algo_select, run_init,
# search_init, search_step, the public entry points.)
#
# search_step: one expansion per call. $v0 = running / found / no path.
# Matches the Python reference: neighbor order up, down, left, right;
# cost = weight of entering a cell; goal test when a cell is expanded.
#
# ONE loop runs every algorithm. What changes per algorithm is a row of
# algo_table below, copied into data.asm's srch_* words by search_init:
#
#   frontier   queue (BFS), stack (DFS), heap (Dijkstra, A*, Greedy), deque (0-1 BFS),
#              called through srch_pushfn / srch_popfn with jalr, so every
#              algorithm pays the same dispatch cost
#   step cost  (terrain & cmask) + cadd: BFS 1 (counts hops), DFS 0, others terrain
#   priority   (g & gmask) + Manhattan if hmul: Dijkstra g, A* g + h, Greedy h
#   always     DFS only: push a seen cell again even if its g didn't improve
#
# Why DFS uses step cost 0: with every step free, "new g < old g" is true only
# the first time a cell is seen (INF -> 0), so its parent is never overwritten,
# while always = 1 still pushes it again. That is exactly the reference DFS:
# mark visited when POPPED, keep the first parent (came_from.setdefault).
# Why BFS uses step cost 1: FIFO pops cells in order of hop count, so the first
# time a cell is seen is also its cheapest, and no cell is pushed twice. That is
# exactly the reference BFS: mark visited when PUSHED.
#
# The search loop invariant (all algorithms):
#   closed[c] = 1    c has been expanded; never expanded again
#   gscore[c] < INF  c has been reached; parent[c] is the cell it was reached
#                    from, so parent links always lead back to the start
#   srch_frcount     entries in the frontier (stale duplicates included)

	.data
# One 16-word row per algorithm, columns at the D_* offsets in consts.asm.
# FR_DIJ_*, FR_GRD_*, DP_INIT and DP_STEP are .eqv names chosen by the build
# (build_demo.asm, or a variant_*.asm for the measurement builds), so a build
# can swap a frontier or the DP sweep without touching this table.
# -1 is written 0xFFFFFFFF here: MARS reads "-" right after a label as a
# subtraction, so ".word heap_pop, -1" fails to assemble.
algo_table:
#	  run_init     run_step     fr_init    fr_push    fr_pop    cmask       cadd gmask       hflag always name         arg
	.word search_init, search_step, q_init,    q_push,    q_pop,    0,          1,   0,          0,    0,     srch_n_bfs,  srch_a_bfs,  0, 0, 0, 0
	.word search_init, search_step, stk_init,  stk_push,  stk_pop,  0,          0,   0,          0,    1,     srch_n_dfs,  srch_a_dfs,  0, 0, 0, 0
	.word search_init, search_step, FR_DIJ_INIT, FR_DIJ_PUSH, FR_DIJ_POP, 0xFFFFFFFF, 0, 0xFFFFFFFF, 0, 0, srch_n_dij, srch_a_dij, 0, 0, 0, 0
	.word search_init, search_step, FR_DIJ_INIT, FR_DIJ_PUSH, FR_DIJ_POP, 0xFFFFFFFF, 0, 0xFFFFFFFF, 2, 0, srch_n_ast, srch_a_ast, 0, 0, 0, 0
	.word search_init, search_step, FR_GRD_INIT, FR_GRD_PUSH, FR_GRD_POP, 0xFFFFFFFF, 0, 0,          1, 0, srch_n_grd, srch_a_grd, 0, 0, 0, 0
	.word search_init, search_step, dq_init,   dq_push,   dq_pop,   0xFFFFFFFF, 0,   0xFFFFFFFF, 0,    0,     srch_n_zbfs, srch_a_zbfs, 0, 0, 0, 0
	.word DP_INIT,     DP_STEP,     0,         0,         0,        0,          0,   0,          0,    0,     srch_n_dp,   srch_a_dp,   0, 0, 0, 0
srch_n_bfs:	.asciiz "BFS"
srch_n_dfs:	.asciiz "DFS"
srch_n_dij:	.asciiz "Dijkstra"
srch_n_ast:	.asciiz "A*"
srch_n_grd:	.asciiz "Greedy"
srch_n_zbfs:	.asciiz "0-1 BFS"
srch_n_dp:	.asciiz "DP sweep"
srch_a_bfs:	.asciiz "bfs"
srch_a_dfs:	.asciiz "dfs"
srch_a_dij:	.asciiz "dijkstra"
srch_a_ast:	.asciiz "astar"
srch_a_grd:	.asciiz "greedy"
srch_a_zbfs:	.asciiz "01bfs"
srch_a_dp:	.asciiz "dp"
	.text

# algo_select(a0 = algorithm id): remember which algorithm the next run_init uses.
algo_select:
	sw	$a0, srch_algo
	jr	$ra

# srch_desc() -> v0 = address of the selected algorithm's algo_table row. Leaf.
srch_desc:
	lw	$v0, srch_algo
	sll	$v0, $v0, 6		# 64 bytes per row
	la	$t0, algo_table
	addu	$v0, $v0, $t0
	jr	$ra

# run_init(): set srch_stepfn and start the selected algorithm (search_init or
# dp_init). Callers then call srch_stepfn with jalr until it returns nonzero.
run_init:
	lw	$t0, srch_algo
	sll	$t0, $t0, 6
	la	$t1, algo_table
	addu	$t0, $t0, $t1
	lw	$t1, D_RUNSTEP($t0)
	sw	$t1, srch_stepfn
	lw	$t1, D_RUNINIT($t0)
	jr	$t1			# tail call: the init routine returns to our caller

# srch_reset(): shared by search_init and dp_init. Leaf.
#   wall border, gscore = INF, parent = -1, closed = 0, counters = 0,
#   neighbor offsets for srch_moves, goal row/col, smallest open weight.
srch_reset:
	li	$t0, WALL
	la	$t1, terrain
	li	$t2, COLS
srch_r_rows:				# rows 0 and 31
	sw	$t0, 0($t1)
	sw	$t0, 3968($t1)		# 31 rows * 128 bytes further
	addiu	$t1, $t1, 4
	addiu	$t2, $t2, -1
	bnez	$t2, srch_r_rows
	la	$t1, terrain
	li	$t2, COLS
srch_r_cols:				# columns 0 and 31
	sw	$t0, 0($t1)
	sw	$t0, 124($t1)
	addiu	$t1, $t1, 128
	addiu	$t2, $t2, -1
	bnez	$t2, srch_r_cols

	li	$t0, INF
	li	$t1, -1
	la	$t2, gscore
	la	$t3, parent
	la	$t4, closed
	la	$t5, terrain
	li	$t6, NCELLS
	li	$t7, 9			# smallest open weight seen so far
srch_r_cells:
	sw	$t0, 0($t2)
	sw	$t1, 0($t3)
	sb	$zero, 0($t4)
	lw	$t8, 0($t5)
	bltz	$t8, srch_r_next	# wall
	slt	$t9, $t8, $t7
	beqz	$t9, srch_r_next
	move	$t7, $t8
srch_r_next:
	addiu	$t2, $t2, 4
	addiu	$t3, $t3, 4
	addiu	$t4, $t4, 1
	addiu	$t5, $t5, 4
	addiu	$t6, $t6, -1
	bnez	$t6, srch_r_cells
	sw	$t7, srch_minw

	sw	$zero, srch_status	# ST_RUNNING
	sw	$zero, srch_expanded
	sw	$zero, srch_frcount
	sw	$zero, srch_frmax
	sw	$zero, path_len
	sw	$zero, path_cost
	sw	$zero, srch_pops
	sw	$zero, srch_scans
	sw	$zero, srch_sifts

	lw	$t0, srch_moves
	la	$t1, srch_nbroff
	bnez	$t0, srch_r_rd
	li	$t2, -32		# up, down, left, right
	sw	$t2, 0($t1)
	li	$t2, 32
	sw	$t2, 4($t1)
	li	$t2, -1
	sw	$t2, 8($t1)
	li	$t2, 1
	sw	$t2, 12($t1)
	li	$t2, 4
	sw	$t2, srch_nbrcnt
	j	srch_r_goal
srch_r_rd:
	li	$t2, 32			# down, right (same relative order)
	sw	$t2, 0($t1)
	li	$t2, 1
	sw	$t2, 4($t1)
	li	$t2, 2
	sw	$t2, srch_nbrcnt
srch_r_goal:
	lw	$t0, maze_goal
	sra	$t1, $t0, 5
	sw	$t1, srch_goalr
	andi	$t1, $t0, 31
	sw	$t1, srch_goalc
	jr	$ra

# srch_manhattan(a0 = cell) -> v0 = |row - goal row| + |col - goal col|. Leaf.
srch_manhattan:
	sra	$t8, $a0, 5
	lw	$t9, srch_goalr
	subu	$t8, $t8, $t9
	abs	$v0, $t8
	andi	$t8, $a0, 31
	lw	$t9, srch_goalc
	subu	$t8, $t8, $t9
	abs	$t8, $t8
	addu	$v0, $v0, $t8
	jr	$ra

# search_init(): set up the selected algorithm and put the start in the frontier.
search_init:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	jal	srch_desc
	move	$s0, $v0		# s0 = this algorithm's row
	lw	$t0, D_PUSH($s0)
	sw	$t0, srch_pushfn
	lw	$t0, D_POP($s0)
	sw	$t0, srch_popfn
	lw	$t0, D_CMASK($s0)
	sw	$t0, srch_cmask
	lw	$t0, D_CADD($s0)
	sw	$t0, srch_cadd
	lw	$t0, D_GMASK($s0)
	sw	$t0, srch_gmask
	lw	$t0, D_ALWAYS($s0)
	sw	$t0, srch_always
	jal	srch_reset

	# heuristic: hflag 1 = always (Greedy), 2 = only when admissible (A*).
	# Manhattan never overestimates when every step costs at least 1; with
	# 0-cost cells it could, so A* falls back to plain Dijkstra there.
	lw	$t0, D_HFLAG($s0)
	li	$t1, 0
	beqz	$t0, srch_i_hset
	li	$t1, 1
	beq	$t0, $t1, srch_i_hset
	lw	$t2, srch_minw
	bgtz	$t2, srch_i_hset
	li	$t1, 0
srch_i_hset:
	sw	$t1, srch_hmul

	lw	$t9, D_FRINIT($s0)
	jalr	$t9			# empty the frontier

	lw	$t0, maze_start		# start and goal must be open
	sll	$t0, $t0, 2
	lw	$t1, terrain($t0)
	bltz	$t1, srch_i_blocked
	lw	$t1, maze_goal
	sll	$t1, $t1, 2
	lw	$t1, terrain($t1)
	bltz	$t1, srch_i_blocked

	sw	$zero, gscore($t0)	# g(start) = 0
	li	$a1, 0			# priority(start) = h(start)
	lw	$t1, srch_hmul
	beqz	$t1, srch_i_push
	lw	$a0, maze_start
	jal	srch_manhattan
	move	$a1, $v0
srch_i_push:
	lw	$a0, maze_start
	li	$a2, 0
	lw	$t9, srch_pushfn
	jalr	$t9
	li	$t0, 1
	sw	$t0, srch_frcount
	sw	$t0, srch_frmax
	j	srch_i_done
srch_i_blocked:
	li	$t0, ST_NOPATH
	sw	$t0, srch_status
srch_i_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# search_step(): pop one cell, expand it. -> v0 = ST_RUNNING / ST_FOUND / ST_NOPATH.
# Registers kept across calls:
#   s0 cur   s1 g(cur)   s2 -> next neighbor offset   s3 neighbors left
#   s4 n     s5 cmask    s6 cadd                      s7 always
search_step:
	addiu	$sp, $sp, -36
	sw	$ra, 32($sp)
	sw	$s0, 28($sp)
	sw	$s1, 24($sp)
	sw	$s2, 20($sp)
	sw	$s3, 16($sp)
	sw	$s4, 12($sp)
	sw	$s5, 8($sp)
	sw	$s6, 4($sp)
	sw	$s7, 0($sp)
	lw	$v0, srch_status
	bnez	$v0, srch_s_return	# already finished: report it again

srch_s_pop:
	lw	$t9, srch_popfn
	jalr	$t9			# v0 = cell or -1
	bltz	$v0, srch_s_nopath	# frontier empty: goal unreachable
	COUNT	(srch_pops)
	lw	$t0, srch_frcount
	addiu	$t0, $t0, -1
	sw	$t0, srch_frcount
	lbu	$t1, closed($v0)
	bnez	$t1, srch_s_pop		# stale duplicate: already expanded, skip
	move	$s0, $v0

	li	$t1, 1			# expand cur
	sb	$t1, closed($s0)
	lw	$t0, srch_expanded
	addiu	$t0, $t0, 1
	sw	$t0, srch_expanded
	TRACE_EXPAND ($s0)
	DRAW_STATE ($s0)
	lw	$t0, maze_goal
	beq	$s0, $t0, srch_s_found

	sll	$t0, $s0, 2
	lw	$s1, gscore($t0)
	la	$s2, srch_nbroff
	lw	$s3, srch_nbrcnt
	lw	$s5, srch_cmask
	lw	$s6, srch_cadd
	lw	$s7, srch_always
srch_s_nbr:
	lw	$t0, 0($s2)
	addu	$s4, $s0, $t0		# n = cur + offset (border is wall: always on the grid)
	sll	$t1, $s4, 2
	lw	$t2, terrain($t1)
	bltz	$t2, srch_s_next	# wall
	COUNT	(srch_scans)		# a move between two open cells: at most E
	lbu	$t3, closed($s4)
	bnez	$t3, srch_s_next	# already expanded
	and	$t2, $t2, $s5
	addu	$t2, $t2, $s6		# t2 = step cost for this algorithm
	addu	$t4, $s1, $t2		# t4 = new g
	lw	$t5, gscore($t1)
	slt	$t6, $t4, $t5
	beqz	$t6, srch_s_same
	sw	$t4, gscore($t1)	# better route: record it
	sw	$s0, parent($t1)
	j	srch_s_push
srch_s_same:
	beqz	$s7, srch_s_next	# nothing new (only DFS pushes anyway)
srch_s_push:
	lw	$t7, srch_gmask
	and	$a1, $t4, $t7		# priority = g part ...
	lw	$t7, srch_hmul
	beqz	$t7, srch_s_prio
	sra	$t8, $s4, 5		# ... + Manhattan distance (A*, Greedy)
	lw	$t9, srch_goalr
	subu	$t8, $t8, $t9
	abs	$t8, $t8
	addu	$a1, $a1, $t8
	andi	$t8, $s4, 31
	lw	$t9, srch_goalc
	subu	$t8, $t8, $t9
	abs	$t8, $t8
	addu	$a1, $a1, $t8
srch_s_prio:
	move	$a0, $s4
	move	$a2, $t2		# step cost (the deque needs it)
	lw	$t9, srch_pushfn
	jalr	$t9
	lw	$t0, srch_frcount
	addiu	$t0, $t0, 1
	sw	$t0, srch_frcount
	lw	$t1, srch_frmax
	slt	$t2, $t1, $t0
	beqz	$t2, srch_s_draw
	sw	$t0, srch_frmax		# new peak
srch_s_draw:
	DRAW_STATE ($s4)
srch_s_next:
	addiu	$s2, $s2, 4
	addiu	$s3, $s3, -1
	bnez	$s3, srch_s_nbr
	STEP_LOOP (srch_s_pop)		# batched build only: next expansion, no return
	li	$v0, ST_RUNNING
	j	srch_s_return

srch_s_found:
	jal	srch_build_path
	li	$v0, ST_FOUND
	j	srch_s_set
srch_s_nopath:
	li	$v0, ST_NOPATH
srch_s_set:
	sw	$v0, srch_status
srch_s_return:
	lw	$s7, 0($sp)
	lw	$s6, 4($sp)
	lw	$s5, 8($sp)
	lw	$s4, 12($sp)
	lw	$s3, 16($sp)
	lw	$s2, 20($sp)
	lw	$s1, 24($sp)
	lw	$s0, 28($sp)
	lw	$ra, 32($sp)
	addiu	$sp, $sp, 36
	jr	$ra

# srch_build_path(): follow parent links from the goal back to the start,
# marking each cell closed = 2 (drawn gold) and totalling moves and cost.
srch_build_path:
	addiu	$sp, $sp, -16
	sw	$ra, 12($sp)
	sw	$s0, 8($sp)
	sw	$s1, 4($sp)
	sw	$s2, 0($sp)
	lw	$s0, maze_goal
	li	$s1, 0			# moves
	li	$s2, 0			# cost
srch_b_loop:
	li	$t0, 2
	sb	$t0, closed($s0)
	DRAW_STATE ($s0)
	lw	$t0, maze_start
	beq	$s0, $t0, srch_b_done
	sll	$t1, $s0, 2
	lw	$t2, terrain($t1)
	addu	$s2, $s2, $t2		# we paid to enter this cell
	addiu	$s1, $s1, 1
	lw	$s0, parent($t1)
	j	srch_b_loop
srch_b_done:
	sw	$s1, path_len
	sw	$s2, path_cost
	lw	$s2, 0($sp)
	lw	$s1, 4($sp)
	lw	$s0, 8($sp)
	lw	$ra, 12($sp)
	addiu	$sp, $sp, 16
	jr	$ra

# srch_graph(): count the maze's size for the complexity bound, after
# run_init (so the border is wall and the move set is chosen). Leaf.
#   graph_v  open cells
#   graph_e  moves from an open cell to an open neighbor, using the active
#            neighbor offsets (4-way: each open pair counts twice, once per
#            direction; right/down: once). A search scans each of these at
#            most once, when it expands the cell the move starts from.
#   graph_h  floor(log2(E + 1)): a heap never holds more than E + 1 entries
#            (the start plus one push per scanned move), so no push or pop
#            moves an entry more than this many levels.
#   graph_r  cells in the rectangle from start to goal (0 if the goal isn't
#            right of and below the start): the DP sweep visits exactly these.
srch_graph:
	li	$t0, 0			# V
	li	$t1, 0			# E
	li	$t2, 0			# cell
	lw	$t7, srch_nbrcnt
srch_g_cell:
	sll	$t3, $t2, 2
	lw	$t4, terrain($t3)
	bltz	$t4, srch_g_next	# wall
	addiu	$t0, $t0, 1
	la	$t5, srch_nbroff
	move	$t6, $t7
srch_g_nbr:
	lw	$t8, 0($t5)
	addu	$t8, $t8, $t2		# neighbor (border is wall, so on the grid)
	sll	$t8, $t8, 2
	lw	$t9, terrain($t8)
	bltz	$t9, srch_g_nn
	addiu	$t1, $t1, 1
srch_g_nn:
	addiu	$t5, $t5, 4
	addiu	$t6, $t6, -1
	bnez	$t6, srch_g_nbr
srch_g_next:
	addiu	$t2, $t2, 1
	slti	$t3, $t2, NCELLS
	bnez	$t3, srch_g_cell
	sw	$t0, graph_v
	sw	$t1, graph_e
	addiu	$t3, $t1, 1		# H = floor(log2(E + 1))
	li	$t4, -1
srch_g_log:
	addiu	$t4, $t4, 1
	srl	$t3, $t3, 1
	bnez	$t3, srch_g_log
	sw	$t4, graph_h
	lw	$t0, maze_start		# R = (goal row - start row + 1) *
	lw	$t1, maze_goal		#     (goal col - start col + 1)
	sra	$t2, $t0, 5
	sra	$t3, $t1, 5
	subu	$t2, $t3, $t2
	andi	$t3, $t0, 31
	andi	$t4, $t1, 31
	subu	$t3, $t4, $t3
	li	$t5, 0
	bltz	$t2, srch_g_r
	bltz	$t3, srch_g_r
	addiu	$t2, $t2, 1
	addiu	$t3, $t3, 1
	mul	$t5, $t2, $t3
srch_g_r:
	sw	$t5, graph_r
	jr	$ra

# srch_print_path(): print "p <cell>" per path cell, start to goal (trace build).
# Walks goal -> start into fr_buf (free once the search is over), then prints
# backwards. Leaf.
srch_print_path:
	lw	$t0, srch_status
	li	$t1, ST_FOUND
	bne	$t0, $t1, srch_p_done
	la	$t2, fr_buf
	lw	$t3, maze_goal
	lw	$t4, maze_start
	li	$t5, 0
srch_p_walk:
	sll	$t6, $t5, 2
	addu	$t6, $t6, $t2
	sw	$t3, 0($t6)
	addiu	$t5, $t5, 1
	beq	$t3, $t4, srch_p_print
	sll	$t6, $t3, 2
	lw	$t3, parent($t6)
	j	srch_p_walk
srch_p_print:
	addiu	$t5, $t5, -1
	bltz	$t5, srch_p_done
	sll	$t6, $t5, 2
	addu	$t6, $t6, $t2
	li	$v0, 11
	li	$a0, 112		# 'p'
	syscall
	li	$a0, 32			# ' '
	syscall
	lw	$a0, 0($t6)
	li	$v0, 1
	syscall
	li	$v0, 11
	li	$a0, 10			# '\n'
	syscall
	j	srch_p_print
srch_p_done:
	jr	$ra
