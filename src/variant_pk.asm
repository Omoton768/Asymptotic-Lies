# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_pk.asm: settings for rungs 5 and 6, the packed-cell core with rung 4's
# frontiers and DP. Only .eqv lines, so it emits nothing. Include it right after
# build_*.asm. DATA_PAD does nothing for the packed core but data.asm needs it.
# Every variant must match the baseline's expansion order, path and counters
# (python3 harness/compare.py --trace src/trace_<variant>.asm).

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	dial_init
.eqv FR_DIJ_PUSH	dial_push
.eqv FR_DIJ_POP		dial_pop
.eqv FR_GRD_INIT	heap4_init
.eqv FR_GRD_PUSH	heap4_push
.eqv FR_GRD_POP		heap4_pop
.eqv DP_INIT		dprow_init
.eqv DP_STEP		dprow_step
