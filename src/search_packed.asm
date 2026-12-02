# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# search_packed.asm: search core for the packed-cell builds (rungs 5 and 6).
# modules_packed.asm includes it instead of search.asm. It has the same
# interface and expansion order, so paths and counters match.
#
# Labels use pk_ except the names shared with search.asm: algo_table,
# srch_n_*, srch_a_*, algo_select, srch_desc, run_init, srch_reset,
# srch_graph, srch_print_path and srch_s_pop (the profiler's step label).
# .data has to end with .text, or code after the .include lands in data.
#
# pk_cells[m] packs a cell into one word, so one lw reads all of it:
#   bits 31..16  g (0xFFFF = not reached)
#   bit  15      closed
#   bits 9..8    parent direction: 0 up, 1 down, 2 left, 3 right
#   bits 3..0    terrain cost 0..9, 15 = wall
#   other bits   0
# m is a layout index, not row-major: only the layout macros (MAP_CELL, NB_*,
# CELL_RC, TRACE_UNMAP) map or step between cells. terrain[] and parent[]
# stay row-major.
# Invariant: closed cells never expand again, a reached cell's parent bits
# lead back to the start, and srch_frcount counts stale duplicates too.
#
# g <= 9 * 899 = 8091 (at most 899 cells entered), so 16 bits is enough.
# GUARD_LT code 61 checks it against 0x7FFF; MARS caps sltiu at 32767.

# pk_step's 64-byte frame: s0-s7, fp and ra at 0..36, then copies of state
# words read every pop (one lw off $sp, not lui + lw). frmax and expanded are
# counted here and written back on return.
.eqv PK_POPFN		40		# srch_popfn
.eqv PK_MOVES		44		# srch_moves: 0 four ways, 1 right/down
.eqv PK_GOALR		48		# srch_goalr
.eqv PK_GOALC		52		# srch_goalc
.eqv PK_FRMAX		56		# srch_frmax
.eqv PK_EXP		60		# srch_expanded

# PK_PAR_* (r): OR a parent direction into bits 9..8 of r (up is 0: no-op).
.macro PK_PAR_UP (%r)
.end_macro

.macro PK_PAR_DOWN (%r)
	ori	%r, %r, 0x100
.end_macro

.macro PK_PAR_LEFT (%r)
	ori	%r, %r, 0x200
.end_macro

.macro PK_PAR_RIGHT (%r)
	ori	%r, %r, 0x300
.end_macro

# PK_NBR(nb, par): check one neighbor of cur, same steps as search.asm's
# srch_s_nbr. nb steps to it (NB_*); par is cur's direction from there (up
# gets PK_PAR_DOWN). In: s0 = cur, v0 = g(cur). Clobbers t0-t9, a0-a2.
.macro PK_NBR (%nb, %par)
	%nb	($a0, $s0, $t0, $t1)	# a0 = n (on the grid: the border is wall)
	sll	$t2, $a0, 2
	addu	$t2, $t2, $s1		# t2 = &pk_cells[n]
	lw	$t3, 0($t2)		# t3 = n's word
	andi	$t4, $t3, 15		# t4 = terrain
	beq	$t4, $s2, pk_n_next	# wall
	COUNT	(srch_scans)		# open-to-open move (at most E)
	andi	$t5, $t3, 0x8000
	bnez	$t5, pk_n_next		# already expanded
	and	$a2, $t4, $s3
	addu	$a2, $a2, $s4		# a2 = step cost
	addu	$t6, $v0, $a2		# t6 = new g
	srl	$t7, $t3, 16		# t7 = old g
	sltu	$t8, $t6, $t7
	beqz	$t8, pk_n_same
	GUARD_LT ($t6, 0x7FFF, 61)	# trace build: new g fits in 16 bits
	sll	$t7, $t6, 16		# better route: new g, terrain, parent,
	or	$t7, $t7, $t4		# and closed 0 (n isn't closed)
	%par	($t7)
	sw	$t7, 0($t2)
	j	pk_n_push
pk_n_same:
	beqz	$s5, pk_n_next		# not better: only DFS pushes anyway
pk_n_push:
	and	$a1, $t6, $s6		# priority = g part ...
	beqz	$s7, pk_n_call
	CELL_RC ($t0, $t1, $a0, $t5)	# ... + Manhattan distance (A*, Greedy)
	lw	$t5, PK_GOALR($sp)
	subu	$t0, $t0, $t5
	abs	$t0, $t0
	lw	$t5, PK_GOALC($sp)
	subu	$t1, $t1, $t5
	abs	$t1, $t1
	addu	$a1, $a1, $t0
	addu	$a1, $a1, $t1
pk_n_call:
	jalr	$a3			# push(a0 = n, a1 = priority, a2 = step cost)
	addiu	$v1, $v1, 1		# frcount++ (frmax: see pk_s_tail)
pk_n_next:
.end_macro

	.data
	.align 2
# One 16-word row per algorithm, columns at the D_* offsets in consts.asm.
# FR_DIJ_*, FR_GRD_*, DP_INIT and DP_STEP come from the build's variant_*.asm.
# -1 is written 0xFFFFFFFF since MARS reads "-" after a label as subtraction.
algo_table:
#	  run_init     run_step     fr_init    fr_push    fr_pop    cmask       cadd gmask       hflag always name         arg
	.word pk_init,     pk_step,     q_init,    q_push,    q_pop,    0,          1,   0,          0,    0,     srch_n_bfs,  srch_a_bfs,  0, 0, 0, 0
	.word pk_init,     pk_step,     stk_init,  stk_push,  stk_pop,  0,          0,   0,          0,    1,     srch_n_dfs,  srch_a_dfs,  0, 0, 0, 0
	.word pk_init,     pk_step,     FR_DIJ_INIT, FR_DIJ_PUSH, FR_DIJ_POP, 0xFFFFFFFF, 0, 0xFFFFFFFF, 0, 0, srch_n_dij, srch_a_dij, 0, 0, 0, 0
	.word pk_init,     pk_step,     FR_DIJ_INIT, FR_DIJ_PUSH, FR_DIJ_POP, 0xFFFFFFFF, 0, 0xFFFFFFFF, 2, 0, srch_n_ast, srch_a_ast, 0, 0, 0, 0
	.word pk_init,     pk_step,     FR_GRD_INIT, FR_GRD_PUSH, FR_GRD_POP, 0xFFFFFFFF, 0, 0,          1, 0, srch_n_grd, srch_a_grd, 0, 0, 0, 0
	.word pk_init,     pk_step,     dq_init,   dq_push,   dq_pop,   0xFFFFFFFF, 0,   0xFFFFFFFF, 0,    0,     srch_n_zbfs, srch_a_zbfs, 0, 0, 0, 0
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
	.align 2
pk_goal:	.word 0		# goal's layout index
pk_start:	.word 0		# start's layout index
	.align 4		# 16-byte cache lines (2x2 cells each with Morton)
pk_cells:	.space 4096	# one word per cell (format at top)
	.text

# algo_select(a0 = algorithm id): pick the algorithm for the next run_init.
algo_select:
	sw	$a0, srch_algo
	jr	$ra

# srch_desc(): v0 = &algo_table[srch_algo] (leaf, clobbers t0).
srch_desc:
	lw	$v0, srch_algo
	sll	$v0, $v0, 6		# 64 bytes per row
	la	$t0, algo_table
	addu	$v0, $v0, $t0
	jr	$ra

# run_init(): set srch_stepfn and tail-call the selected init. After that,
# jalr srch_stepfn until it returns nonzero.
run_init:
	lw	$t0, srch_algo
	sll	$t0, $t0, 6
	la	$t1, algo_table
	addu	$t0, $t0, $t1
	lw	$t1, D_RUNSTEP($t0)
	sw	$t1, srch_stepfn
	lw	$t1, D_RUNINIT($t0)
	jr	$t1			# tail call: init returns to our caller

# srch_reset(): wall the border, set srch_minw, zero status and counters, set
# neighbor offsets and goal row/col (leaf, clobbers t0-t2, t5-t9). Unlike
# search.asm's, it skips gscore, parent and closed. dp_rolling.asm uses it too.
srch_reset:
	li	$t0, WALL
	la	$t1, terrain
	li	$t2, COLS
pk_r_rows:				# rows 0 and 31
	sw	$t0, 0($t1)
	sw	$t0, 3968($t1)		# 31 rows * 128 bytes further
	addiu	$t1, $t1, 4
	addiu	$t2, $t2, -1
	bnez	$t2, pk_r_rows
	la	$t1, terrain
	li	$t2, COLS
pk_r_cols:				# columns 0 and 31
	sw	$t0, 0($t1)
	sw	$t0, 124($t1)
	addiu	$t1, $t1, 128
	addiu	$t2, $t2, -1
	bnez	$t2, pk_r_cols

	la	$t5, terrain
	li	$t6, NCELLS
	li	$t7, 9			# smallest open weight seen so far
pk_r_cells:
	lw	$t8, 0($t5)
	bltz	$t8, pk_r_next		# wall
	slt	$t9, $t8, $t7
	beqz	$t9, pk_r_next
	move	$t7, $t8
pk_r_next:
	addiu	$t5, $t5, 4
	addiu	$t6, $t6, -1
	bnez	$t6, pk_r_cells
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
	bnez	$t0, pk_r_rd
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
	j	pk_r_goal
pk_r_rd:
	li	$t2, 32			# down, right (same relative order)
	sw	$t2, 0($t1)
	li	$t2, 1
	sw	$t2, 4($t1)
	li	$t2, 2
	sw	$t2, srch_nbrcnt
pk_r_goal:
	lw	$t0, maze_goal
	sra	$t1, $t0, 5
	sw	$t1, srch_goalr
	andi	$t1, $t0, 31
	sw	$t1, srch_goalc
	jr	$ra

# pk_init(): search.asm's search_init on pk_cells. Sets up the frontier and
# pk_cells and pushes the start, or sets ST_NOPATH if start or goal is a wall.
pk_init:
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

	# hflag 1 = always (Greedy), 2 = only when no open cell costs 0 (A*),
	# since a 0-cost cell lets Manhattan overestimate.
	lw	$t0, D_HFLAG($s0)
	li	$t1, 0
	beqz	$t0, pk_i_hset
	li	$t1, 1
	beq	$t0, $t1, pk_i_hset
	lw	$t2, srch_minw
	bgtz	$t2, pk_i_hset
	li	$t1, 0
pk_i_hset:
	sw	$t1, srch_hmul

	lw	$t9, D_FRINIT($s0)
	jalr	$t9			# empty the frontier

	# pk_cells[MAP_CELL(i)] = 0xFFFF0000 | (terrain[i] & 15); a wall gives 15.
	la	$t0, terrain
	la	$t1, pk_cells
	li	$t2, 0			# t2 = i, row-major
	lui	$t3, 0xFFFF		# t3 = g field 0xFFFF
pk_i_cells:
	lw	$t4, 0($t0)
	andi	$t4, $t4, 15
	or	$t4, $t4, $t3
	MAP_CELL ($t5, $t2, $t6, $t7)
	sll	$t5, $t5, 2
	addu	$t5, $t5, $t1
	sw	$t4, 0($t5)
	addiu	$t0, $t0, 4
	addiu	$t2, $t2, 1
	slti	$t6, $t2, NCELLS
	bnez	$t6, pk_i_cells
	lw	$t0, maze_goal
	MAP_CELL ($t2, $t0, $t3, $t4)
	sw	$t2, pk_goal
	lw	$t0, maze_start
	MAP_CELL ($t2, $t0, $t3, $t4)
	sw	$t2, pk_start

	lw	$t0, maze_start		# start and goal must be open
	sll	$t0, $t0, 2
	lw	$t0, terrain($t0)
	bltz	$t0, pk_i_blocked
	lw	$t0, maze_goal
	sll	$t0, $t0, 2
	lw	$t0, terrain($t0)
	bltz	$t0, pk_i_blocked

	lw	$a0, pk_start
	sll	$t0, $a0, 2
	addu	$t0, $t0, $t1		# t1 is still &pk_cells
	lw	$t2, 0($t0)
	andi	$t2, $t2, 0xFFFF	# g(start) = 0
	sw	$t2, 0($t0)
	li	$a1, 0			# priority(start) = h(start)
	lw	$t0, srch_hmul
	beqz	$t0, pk_i_push
	CELL_RC ($t2, $t3, $a0, $t4)
	lw	$t4, srch_goalr
	subu	$t2, $t2, $t4
	abs	$t2, $t2
	lw	$t4, srch_goalc
	subu	$t3, $t3, $t4
	abs	$t3, $t3
	addu	$a1, $t2, $t3
pk_i_push:
	li	$a2, 0
	lw	$t9, srch_pushfn
	jalr	$t9
	li	$t0, 1
	sw	$t0, srch_frcount
	sw	$t0, srch_frmax
	j	pk_i_done
pk_i_blocked:
	li	$t0, ST_NOPATH
	sw	$t0, srch_status
pk_i_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# pk_step(): pop and expand one cell (the batched build's STEP_LOOP does the
# whole search). Returns v0 = ST_RUNNING, ST_FOUND or ST_NOPATH.
# Held for the whole call (the frontier routines leave these alone):
#   s0 cur (layout index)  s1 &pk_cells  s2 15 (wall)  s3 cmask
#   s4 cadd                s5 always     s6 gmask      s7 hmul
#   a3 push routine        v1 srch_frcount             fp goal (layout index)
# v0 is g(cur) from TRACE_EXPAND to the next pop (push leaves it alone).
# frmax is checked once per expansion, since frcount only grows between pops.
pk_step:
	addiu	$sp, $sp, -64
	sw	$ra, 36($sp)
	sw	$fp, 32($sp)
	sw	$s7, 28($sp)
	sw	$s6, 24($sp)
	sw	$s5, 20($sp)
	sw	$s4, 16($sp)
	sw	$s3, 12($sp)
	sw	$s2, 8($sp)
	sw	$s1, 4($sp)
	sw	$s0, 0($sp)
	lw	$v0, srch_status
	bnez	$v0, pk_s_restore	# already finished: report it again
	la	$s1, pk_cells
	li	$s2, 15
	lw	$s3, srch_cmask
	lw	$s4, srch_cadd
	lw	$s5, srch_always
	lw	$s6, srch_gmask
	lw	$s7, srch_hmul
	lw	$a3, srch_pushfn
	lw	$v1, srch_frcount
	lw	$fp, pk_goal
	lw	$t0, srch_popfn
	sw	$t0, PK_POPFN($sp)
	lw	$t0, srch_moves
	sw	$t0, PK_MOVES($sp)
	lw	$t0, srch_goalr
	sw	$t0, PK_GOALR($sp)
	lw	$t0, srch_goalc
	sw	$t0, PK_GOALC($sp)
	lw	$t0, srch_frmax
	sw	$t0, PK_FRMAX($sp)
	lw	$t0, srch_expanded
	sw	$t0, PK_EXP($sp)

srch_s_pop:
	lw	$t9, PK_POPFN($sp)
	jalr	$t9			# v0 = layout index, or -1
	bltz	$v0, pk_s_nopath	# frontier empty: goal unreachable
	COUNT	(srch_pops)
	addiu	$v1, $v1, -1		# frcount--
	sll	$t0, $v0, 2
	addu	$t0, $t0, $s1		# t0 = &pk_cells[popped]
	lw	$t1, 0($t0)
	andi	$t2, $t1, 0x8000
	bnez	$t2, srch_s_pop		# stale duplicate, skip
	move	$s0, $v0
	ori	$t1, $t1, 0x8000	# mark cur closed
	sw	$t1, 0($t0)
	lw	$t2, PK_EXP($sp)
	addiu	$t2, $t2, 1
	sw	$t2, PK_EXP($sp)
	TRACE_UNMAP ($t9, $s0)		# trace build: print cur (row-major)
	TRACE_EXPAND ($t9)
	srl	$v0, $t1, 16		# v0 = g(cur)
	beq	$s0, $fp, pk_s_found
	lw	$t0, PK_MOVES($sp)
	bnez	$t0, pk_s_rd
	PK_NBR	(NB_UP, PK_PAR_DOWN)	# same order as search.asm
	PK_NBR	(NB_DOWN, PK_PAR_UP)
	PK_NBR	(NB_LEFT, PK_PAR_RIGHT)
	PK_NBR	(NB_RIGHT, PK_PAR_LEFT)
pk_s_tail:
	lw	$t0, PK_FRMAX($sp)	# frmax = max(frmax, frcount)
	slt	$t1, $t0, $v1
	beqz	$t1, pk_s_next
	sw	$v1, PK_FRMAX($sp)
pk_s_next:
	STEP_LOOP (srch_s_pop)		# batched build: loop without returning
	li	$v0, ST_RUNNING
	j	pk_s_save
pk_s_rd:				# right/down moves only
	PK_NBR	(NB_DOWN, PK_PAR_UP)
	PK_NBR	(NB_RIGHT, PK_PAR_LEFT)
	j	pk_s_tail

# Goal expanded: follow the parent bits back to the start, summing moves and
# terrain, and fill parent[] (row-major) for srch_print_path.
#   t0 cur, row-major   t1 cur, layout index   t2 start, layout index
#   t3 moves            t4 cost                t5 &parent
pk_s_found:
	lw	$t0, maze_goal
	move	$t1, $s0
	lw	$t2, pk_start
	li	$t3, 0
	li	$t4, 0
	la	$t5, parent
	beq	$t1, $t2, pk_w_done	# the goal is the start: no moves
pk_w_loop:
	GUARD_LT ($t3, 1024, 62)	# trace build: fewer moves than cells
	sll	$t6, $t1, 2
	addu	$t6, $t6, $s1
	lw	$t6, 0($t6)		# t6 = cur's word
	andi	$t7, $t6, 15
	addu	$t4, $t4, $t7		# we paid to enter this cell
	addiu	$t3, $t3, 1
	sll	$t7, $t0, 2
	addu	$t7, $t7, $t5		# t7 = &parent[cur]
	srl	$t6, $t6, 8
	andi	$t6, $t6, 3		# t6 = parent direction
	beqz	$t6, pk_w_up		# 0 up
	addiu	$t6, $t6, -2
	bltz	$t6, pk_w_down		# 1 down
	beqz	$t6, pk_w_left		# 2 left
	NB_RIGHT ($t1, $t1, $t8, $t9)	# 3 right
	addiu	$t0, $t0, 1
	j	pk_w_link
pk_w_up:
	NB_UP	($t1, $t1, $t8, $t9)
	addiu	$t0, $t0, -32
	j	pk_w_link
pk_w_down:
	NB_DOWN	($t1, $t1, $t8, $t9)
	addiu	$t0, $t0, 32
	j	pk_w_link
pk_w_left:
	NB_LEFT	($t1, $t1, $t8, $t9)
	addiu	$t0, $t0, -1
pk_w_link:
	sw	$t0, 0($t7)		# parent[cur] = previous path cell
	bne	$t1, $t2, pk_w_loop
pk_w_done:
	sll	$t7, $t0, 2		# t0 is the start now
	addu	$t7, $t7, $t5
	li	$t6, -1
	sw	$t6, 0($t7)		# parent[start] = -1
	sw	$t3, path_len
	sw	$t4, path_cost
	li	$v0, ST_FOUND
	j	pk_s_set
pk_s_nopath:
	li	$v0, ST_NOPATH
pk_s_set:
	sw	$v0, srch_status
pk_s_save:				# write back the register copies
	sw	$v1, srch_frcount
	lw	$t0, PK_FRMAX($sp)
	sw	$t0, srch_frmax
	lw	$t0, PK_EXP($sp)
	sw	$t0, srch_expanded
pk_s_restore:
	lw	$s0, 0($sp)
	lw	$s1, 4($sp)
	lw	$s2, 8($sp)
	lw	$s3, 12($sp)
	lw	$s4, 16($sp)
	lw	$s5, 20($sp)
	lw	$s6, 24($sp)
	lw	$s7, 28($sp)
	lw	$fp, 32($sp)
	lw	$ra, 36($sp)
	addiu	$sp, $sp, 64
	jr	$ra

# srch_graph(): fill in the graph_* counts for the complexity bounds. Call it
# after run_init (leaf, clobbers t0-t9).
#   graph_v  open cells
#   graph_e  open-to-open moves (4-way counts both directions)
#   graph_h  floor(log2(E + 1)), the heap depth bound
#   graph_r  cells in the start-to-goal rectangle the DP sweep visits (0 if
#            the goal isn't right of and below the start)
srch_graph:
	li	$t0, 0			# V
	li	$t1, 0			# E
	li	$t2, 0			# cell
	lw	$t7, srch_nbrcnt
pk_g_cell:
	sll	$t3, $t2, 2
	lw	$t4, terrain($t3)
	bltz	$t4, pk_g_next		# wall
	addiu	$t0, $t0, 1
	la	$t5, srch_nbroff
	move	$t6, $t7
pk_g_nbr:
	lw	$t8, 0($t5)
	addu	$t8, $t8, $t2		# neighbor (border is wall, so on the grid)
	sll	$t8, $t8, 2
	lw	$t9, terrain($t8)
	bltz	$t9, pk_g_nn
	addiu	$t1, $t1, 1
pk_g_nn:
	addiu	$t5, $t5, 4
	addiu	$t6, $t6, -1
	bnez	$t6, pk_g_nbr
pk_g_next:
	addiu	$t2, $t2, 1
	slti	$t3, $t2, NCELLS
	bnez	$t3, pk_g_cell
	sw	$t0, graph_v
	sw	$t1, graph_e
	addiu	$t3, $t1, 1		# H = floor(log2(E + 1))
	li	$t4, -1
pk_g_log:
	addiu	$t4, $t4, 1
	srl	$t3, $t3, 1
	bnez	$t3, pk_g_log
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
	bltz	$t2, pk_g_r
	bltz	$t3, pk_g_r
	addiu	$t2, $t2, 1
	addiu	$t3, $t3, 1
	mul	$t5, $t2, $t3
pk_g_r:
	sw	$t5, graph_r
	jr	$ra

# srch_print_path(): trace build, print "p <cell>" per path cell, start to
# goal, if one was found (leaf, clobbers t0-t6, a0, v0). It copies the
# parent[] chain into fr_buf (free after the search) and prints it backwards.
srch_print_path:
	lw	$t0, srch_status
	li	$t1, ST_FOUND
	bne	$t0, $t1, pk_p_done
	la	$t2, fr_buf
	lw	$t3, maze_goal
	lw	$t4, maze_start
	li	$t5, 0
pk_p_walk:
	sll	$t6, $t5, 2
	addu	$t6, $t6, $t2
	sw	$t3, 0($t6)
	addiu	$t5, $t5, 1
	beq	$t3, $t4, pk_p_print
	sll	$t6, $t3, 2
	lw	$t3, parent($t6)
	j	pk_p_walk
pk_p_print:
	addiu	$t5, $t5, -1
	bltz	$t5, pk_p_done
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
	j	pk_p_print
pk_p_done:
	jr	$ra
