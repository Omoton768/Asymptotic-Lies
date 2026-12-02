# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_dialb.asm: .eqv choices for rung 2 plus Dial's buckets for Dijkstra and A*
# and nothing else, to measure Dial on its own.

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	dial_init
.eqv FR_DIJ_PUSH	dial_push
.eqv FR_DIJ_POP		dial_pop
.eqv FR_GRD_INIT	heap_init
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dp_init
.eqv DP_STEP		dp_step
