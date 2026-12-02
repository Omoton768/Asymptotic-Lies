# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# data.asm: every array and variable the search touches (data only, no code).
# demo.asm and measure_main.asm include it right after the maze file, which
# defines terrain, maze_start and maze_goal, so the addresses match.
# Cell i is row*32 + col. terrain[i] is -1 for a wall, else the cost (0..9) of
# entering it. srch_reset walls the outer ring, so the search never bounds-checks.

	.align 2

# ---- per-cell arrays, indexed by cell number ------------------------------
# DATA_PAD is 0, or 16 (one cache line) in the padded variants. Unpadded,
# gscore[i] and parent[i] are 4 KB apart and collide in a direct-mapped cache
# of 4 KB or less.
	.space DATA_PAD
gscore:		.space 4096	# best known cost from start; INF = not reached yet
	.space DATA_PAD
parent:		.space 4096	# cell we reached it from; -1 = none
	.space DATA_PAD
closed:		.space 1024	# one byte per cell: 0 not expanded, 1 expanded, 2 on the final path
	.space DATA_PAD

# ---- the frontier ----------------------------------------------------------
# One buffer for every frontier module, so each algorithm's frontier sits at
# the same address. It holds 4096 heap entries; a search pushes at most
# 1 + 4*900 = 3601, so it never fills. fio_load_maze also reads files into it.
fr_buf:		.space 32768

# frontier bookkeeping (each frontier module owns its own words)
q_head:		.word 0		# queue: index of the oldest entry
q_tail:		.word 0		# queue: index one past the newest entry
stk_top:	.word 0		# stack: number of entries
heap_size:	.word 0		# heap: number of entries
heap_seq:	.word 0		# heap: push counter, breaks ties first-in-first-out
dq_head:	.word 0		# deque: index of the front entry
dq_tail:	.word 0		# deque: index one past the back entry

# ---- search state that survives between search_step calls ------------------
srch_algo:	.word 0		# selected algorithm id (A_BFS ...)
srch_moves:	.word 0		# 0 = up/down/left/right, 1 = right/down only
srch_status:	.word 0		# ST_RUNNING, ST_FOUND or ST_NOPATH
srch_stepfn:	.word 0		# the selected algorithm's step routine
srch_pushfn:	.word 0		# frontier push routine
srch_popfn:	.word 0		# frontier pop routine
srch_cmask:	.word 0		# step cost = (terrain & cmask) + cadd
srch_cadd:	.word 0
srch_gmask:	.word 0		# priority = (g & gmask) + heuristic
srch_hmul:	.word 0		# 1 = add Manhattan distance to the priority
srch_always:	.word 0		# 1 = re-push seen cells (DFS)
srch_goalr:	.word 0		# goal row and column, for the heuristic
srch_goalc:	.word 0
srch_minw:	.word 0		# smallest weight of any open cell
srch_nbrcnt:	.word 4		# number of neighbor offsets in use
srch_nbroff:	.word -32, 32, -1, 1	# up, down, left, right (or down, right); set by srch_reset

# ---- counters (what we measure) --------------------------------------------
srch_expanded:	.word 0		# cells expanded (stale pops don't count)
srch_frcount:	.word 0		# frontier entries now, stale ones included
srch_frmax:	.word 0		# peak of srch_frcount
path_len:	.word 0		# moves on the final path
path_cost:	.word 0		# sum of entered-cell weights on the final path

# ---- operation counts and graph size (the complexity bound) ----------------
# Counted only in the demo and trace builds. pops + scans + sifts never exceeds
# a bound computed from V and E (stats.asm draws it, the harness checks it).
srch_pops:	.word 0		# frontier pops, stale ones included (DP: cells swept)
srch_scans:	.word 0		# moves looked at from an expanded cell into an open cell
srch_sifts:	.word 0		# heap entries moved one level by a push or a pop
graph_v:	.word 0		# open cells (srch_graph)
graph_e:	.word 0		# moves between open cells with the current move set
graph_h:	.word 0		# floor(log2(E + 1)), the height of a heap of E + 1 entries
graph_r:	.word 0		# cells in the start-goal rectangle (what the DP sweep visits)

# ---- DP sweep state ---------------------------------------------------------
dp_cur:		.word 0		# next cell to compute
dp_c0:		.word 0		# first column of the start-goal rectangle
dp_c1:		.word 0		# last column of the rectangle
