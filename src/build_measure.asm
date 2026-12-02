# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# build_measure.asm: same macro names as build_demo.asm, empty bodies.
#
# An empty macro body assembles to zero instructions (tested in MARS 4.5), so
# the measurement build executes no drawing or tracing code at all.

.macro DRAW_STATE (%cell)
.end_macro

.macro TRACE_EXPAND (%cell)
.end_macro

.macro TRACE_PATH
.end_macro

# Operation counters: empty here, so they cost the measured search nothing.
.macro COUNT (%lab)
.end_macro

.macro TRACE_GRAPH
.end_macro

.macro SLEEP (%ms)
.end_macro

# STEP_LOOP(label): only the batched measurement build (build_batch.asm) has a
# body. Everywhere else a step returns after one expansion.
.macro STEP_LOOP (%lab)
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
