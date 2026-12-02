# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_h4.asm: .eqv choices for rung 3, rung 2 plus the cache-line-aligned 4-ary
# heap (heap4.asm) for Dijkstra, A* and Greedy and the rolling-row DP (dp_rolling.asm).

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	heap4_init
.eqv FR_DIJ_PUSH	heap4_push
.eqv FR_DIJ_POP		heap4_pop
.eqv FR_GRD_INIT	heap4_init
.eqv FR_GRD_PUSH	heap4_push
.eqv FR_GRD_POP		heap4_pop
.eqv DP_INIT		dprow_init
.eqv DP_STEP		dprow_step
