# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_base.asm: which data layout and frontiers a measurement build uses. Only .eqv
# lines, so it emits nothing. Include it right after the build_*.asm file.
# This one: baseline: the layout and frontiers the demo uses.
# Every variant must produce exactly the baseline's expansion order, path and
# counters (python3 harness/compare.py --trace src/trace_<variant>.asm).

.eqv DATA_PAD		0
.eqv FR_DIJ_INIT	heap_init
.eqv FR_DIJ_PUSH	heap_push
.eqv FR_DIJ_POP		heap_pop
.eqv FR_GRD_INIT	heap_init
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dp_init
.eqv DP_STEP		dp_step
