# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# variant_dialb.asm: which data layout and frontiers a measurement build uses. Only .eqv
# lines, so it emits nothing. Include it right after the build_*.asm file.
# This one: padding + Dial's buckets for Dijkstra and A*, the binary heap for Greedy, and the
# table DP: Dial's change on its own (rung 4 also swaps in the 4-ary heap and rolling DP).

.eqv DATA_PAD		16
.eqv FR_DIJ_INIT	dial_init
.eqv FR_DIJ_PUSH	dial_push
.eqv FR_DIJ_POP		dial_pop
.eqv FR_GRD_INIT	heap_init
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dp_init
.eqv DP_STEP		dp_step
