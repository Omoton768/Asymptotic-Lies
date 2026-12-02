# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# data.asm: every array and variable the search touches. Data only.
#
# Declared above main in both entry files, so demo and measure put everything
# at the same addresses. terrain, maze_start and maze_goal come from the maze
# file included just before this one, not from here.
#
# Contract (decided):
#   cell i = r*32 + c. terrain[i] = -1 wall, else cost of ENTERING cell i (0..9).
#   The outer ring is always wall (search_init enforces it), so a neighbor of
#   an open cell is always on the grid and the search does no bounds checks.
#   Neighbor order up, down, left, right = offsets -32, +32, -1, +1.

	.align 2

# ---- per-cell arrays, indexed by cell number ------------------------------
# DATA_PAD (0, or 16 = one cache line in the padded variants; see
# variant_pad.asm) offsets each array from the one before. Every array here
# is 4096 bytes, a multiple of any power-of-two cache's size up to 4 KB, so
# without padding terrain[i], gscore[i] and parent[i] all fall in the same
# set of a direct-mapped cache and evict each other.
	.space DATA_PAD
gscore:		.space 4096	# best known cost from start; INF = not reached yet
	.space DATA_PAD
parent:		.space 4096	# cell we reached it from; -1 = none
	.space DATA_PAD
closed:		.space 1024	# one byte per cell: 0 not expanded, 1 expanded, 2 on the final path
	.space DATA_PAD

# ---- the frontier ----------------------------------------------------------
# ONE buffer shared by the queue, stack, heap and deque. Only one algorithm
# runs at a time, and sharing means every algorithm's frontier sits at the
# same address, so cache results aren't skewed by where a buffer landed.
# 4096 entries x 8 bytes: heap entries are (key, cell) pairs; the others use
# one word per entry. With a wall border at most 1 + 4*900 = 3601 cells are
# ever pushed, so 4096 never fills.
fr_buf:		.space 32768

# frontier bookkeeping (each frontier module owns its own words)
q_head:		.word 0		# queue: index of the oldest entry
q_tail:		.word 0		# queue: index one past the newest entry
stk_top:	.word 0		# stack: number of entries
heap_size:	.word 0		# heap: number of entries
heap_seq:	.word 0		# heap: push counter, breaks priority ties first-in-first-out
dq_head:	.word 0		# deque: index of the front entry
dq_tail:	.word 0		# deque: index one past the back entry

# ---- search state that survives between search_step calls ------------------
srch_algo:	.word 0		# selected algorithm id (A_BFS ...)
srch_moves:	.word 0		# 0 = up/down/left/right, 1 = right/down only
srch_status:	.word 0		# ST_RUNNING / ST_FOUND / ST_NOPATH
srch_stepfn:	.word 0		# step routine of the selected algorithm (search_step or dp_step)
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
srch_nbroff:	.word -32, 32, -1, 1	# active neighbor offsets (filled by srch_reset)

# ---- counters (what we measure) --------------------------------------------
srch_expanded:	.word 0		# cells expanded (real pops)
srch_frcount:	.word 0		# entries in the frontier right now (stale included)
srch_frmax:	.word 0		# peak of srch_frcount
path_len:	.word 0		# moves on the final path
path_cost:	.word 0		# sum of entered-cell weights on the final path

# ---- operation counts and graph size (the complexity bound) ----------------
# Counted only in the demo and trace builds (the COUNT macro is empty in the
# measurement build). Work = pops + scans + sifts, and for every algorithm it
# can never exceed a bound worked out from V and E (stats.asm, harness):
srch_pops:	.word 0		# cells taken off the frontier, stale ones included
				# (DP: cells swept)
srch_scans:	.word 0		# moves looked at from an expanded cell into an open cell
srch_sifts:	.word 0		# heap entries moved one level by a push or a pop
graph_v:	.word 0		# open cells (srch_graph)
graph_e:	.word 0		# moves between open cells with the current move set
graph_h:	.word 0		# floor(log2(E + 1)): the tallest a heap of E + 1 entries gets
graph_r:	.word 0		# cells in the start-goal rectangle (what the DP sweep visits)

# ---- DP sweep state ---------------------------------------------------------
dp_cur:		.word 0		# next cell to compute
dp_c0:		.word 0		# first column of the start->goal rectangle
dp_c1:		.word 0		# last column of the rectangle
