# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_pkbase.asm: settings for rungs 5a and 6a, the packed-cell core with
# the baseline binary heap. Only .eqv lines, so it emits nothing. Include it
# right after build_*.asm. Rung 5a differs from rung 2 only in data layout and
# DP (the packed builds have no table DP, so they use the rolling sweep).

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	heap_init
.eqv FR_DIJ_PUSH	heap_push
.eqv FR_DIJ_POP		heap_pop
.eqv FR_GRD_INIT	heap_init
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dprow_init
.eqv DP_STEP		dprow_step
