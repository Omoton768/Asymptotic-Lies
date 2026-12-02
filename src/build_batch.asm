# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# build_batch.asm: build_measure.asm's empty macros, except STEP_LOOP, which
# makes search_step and dp_step run the whole search in one call. The per-step
# call overhead is then paid once instead of once per expansion; the cells and
# the answer stay the same. Used by measure_batch.asm and most measure_*.asm.

.macro DRAW_STATE (%cell)
.end_macro

.macro TRACE_EXPAND (%cell)
.end_macro

.macro TRACE_PATH
.end_macro

.macro SLEEP (%ms)
.end_macro

.macro COUNT (%lab)
.end_macro

.macro TRACE_GRAPH
.end_macro

# STEP_LOOP(label): jump to the next expansion instead of returning. The search
# still returns through its found and no-path exits.
.macro STEP_LOOP (%lab)
	j	%lab
.end_macro

.macro TRACE_UNMAP (%dst, %src)
.end_macro

.macro GUARD_LT (%reg, %limit, %code)
.end_macro
