# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_dprow.asm: .eqv choices for the baseline plus the rolling-row DP
# (dp_rolling.asm) and nothing else, to measure that change on its own.

.eqv DATA_PAD		0
.eqv FR_DIJ_INIT	heap_init
.eqv FR_DIJ_PUSH	heap_push
.eqv FR_DIJ_POP		heap_pop
.eqv FR_GRD_INIT	heap_init
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dprow_init
.eqv DP_STEP		dprow_step
