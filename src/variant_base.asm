# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_base.asm: .eqv choices for the baseline, the same ones build_demo.asm makes.
# A variant emits nothing; include it right after build_*.asm. Every variant must
# match the baseline's expansion order, path and counters exactly.

.eqv DATA_PAD		0
.eqv FR_DIJ_INIT	heap_init
.eqv FR_DIJ_PUSH	heap_push
.eqv FR_DIJ_POP		heap_pop
.eqv FR_GRD_INIT	heap_init
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dp_init
.eqv DP_STEP		dp_step
