# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_pad.asm: .eqv choices for rung 2, the baseline plus one cache line
# (16 bytes) of padding between the per-cell arrays.

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	heap_init
.eqv FR_DIJ_PUSH	heap_push
.eqv FR_DIJ_POP		heap_pop
.eqv FR_GRD_INIT	heap_init
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dp_init
.eqv DP_STEP		dp_step
