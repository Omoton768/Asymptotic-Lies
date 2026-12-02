# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# build_batch.asm: the measurement build's macros (all empty), except
# STEP_LOOP, which jumps back to the top of the step instead of returning.
# Used only by measure_batch.asm: search_step and dp_step then run a whole
# search in ONE call, so the per-step procedure overhead (saving and
# restoring 9 registers on the stack, the call and return, re-reading the
# status word) is paid once instead of once per expansion. Same algorithm,
# same cells, same answer; only that constant changes.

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

# Go straight to the next expansion (the search ends through its found / no
# path exits, which do return).
.macro STEP_LOOP (%lab)
	j	%lab
.end_macro

# TRACE_UNMAP(dst, src): the packed-cell builds' trace hook (cell index in
# the build's memory layout -> row-major cell number). Empty here.
.macro TRACE_UNMAP (%dst, %src)
.end_macro

# GUARD_LT(reg, limit, code): the trace build stops with "GUARD FAILED code"
# if reg >= limit (unsigned), so a packing or capacity limit can't be
# exceeded silently. Empty here: measured builds pay nothing.
.macro GUARD_LT (%reg, %limit, %code)
.end_macro
