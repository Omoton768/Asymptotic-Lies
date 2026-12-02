# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_h4.asm: which data layout and frontiers a measurement build uses. Only .eqv
# lines, so it emits nothing. Include it right after the build_*.asm file.
# This one: rung 3: padding + the cache-line-aligned 4-ary heap (heap4.asm) for Dijkstra, A* and
# Greedy + the rolling-row DP sweep (dp_rolling.asm).
# Every variant must produce exactly the baseline's expansion order, path and
# counters (python3 harness/compare.py --trace src/trace_<variant>.asm).

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	heap4_init
.eqv FR_DIJ_PUSH	heap4_push
.eqv FR_DIJ_POP		heap4_pop
.eqv FR_GRD_INIT	heap4_init
.eqv FR_GRD_PUSH	heap4_push
.eqv FR_GRD_POP		heap4_pop
.eqv DP_INIT		dprow_init
.eqv DP_STEP		dprow_step
