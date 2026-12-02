# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_dial.asm: which data layout and frontiers a measurement build uses. Only .eqv
# lines, so it emits nothing. Include it right after the build_*.asm file.
# This one: rung 4: padding + Dial's bucket queue (dial.asm) for Dijkstra and A* (Greedy's
# priorities aren't monotone, so it keeps the 4-ary heap) + the rolling-row DP.
# Every variant must produce exactly the baseline's expansion order, path and
# counters (python3 harness/compare.py --trace src/trace_<variant>.asm).

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	dial_init
.eqv FR_DIJ_PUSH	dial_push
.eqv FR_DIJ_POP		dial_pop
.eqv FR_GRD_INIT	heap4_init
.eqv FR_GRD_PUSH	heap4_push
.eqv FR_GRD_POP		heap4_pop
.eqv DP_INIT		dprow_init
.eqv DP_STEP		dprow_step
