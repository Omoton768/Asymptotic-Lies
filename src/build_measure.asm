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
