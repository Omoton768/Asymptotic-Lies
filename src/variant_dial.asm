# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_dial.asm: .eqv choices for rung 4, rung 3 except Dijkstra and A* use Dial's
# buckets (dial.asm). Greedy's priorities aren't monotone, so it keeps the 4-ary heap.

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	dial_init
.eqv FR_DIJ_PUSH	dial_push
.eqv FR_DIJ_POP		dial_pop
.eqv FR_GRD_INIT	heap4_init
.eqv FR_GRD_PUSH	heap4_push
.eqv FR_GRD_POP		heap4_pop
.eqv DP_INIT		dprow_init
.eqv DP_STEP		dprow_step
