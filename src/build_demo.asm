# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# build_demo.asm: macros with real bodies (DRAW_STATE, SLEEP, ...).
#
# Only .macro definitions: no .data, no code. Same macro names as
# build_measure.asm and build_trace.asm.
# A macro is text substitution, so its body must be valid for every argument:
# pass registers only, and never pass $a0/$a1 into a body that writes $a0/$a1.
#
# DRAW_STATE calls rend_cell, which clobbers $t0-$t9, $a0-$a3 and $ra. The
# measurement build's DRAW_STATE is empty, so a value kept in a $t register
# across DRAW_STATE survives there and silently breaks only the demo. Keep
# anything you need afterwards in an $s register.

# The demo always uses the baseline data layout and frontiers. These are the
# same choices src/variant_base.asm makes for the measurement builds (see
# src/variants.md); the experimental variants exist only in measure_*.asm.
.eqv DATA_PAD		0		# no padding between the per-cell arrays
.eqv FR_DIJ_INIT	heap_init	# Dijkstra and A*: binary heap
.eqv FR_DIJ_PUSH	heap_push
.eqv FR_DIJ_POP		heap_pop
.eqv FR_GRD_INIT	heap_init	# Greedy: binary heap
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dp_init		# right/down DP: the full-table sweep
.eqv DP_STEP		dp_step

# Redraw one cell from the state arrays. %cell: register holding the cell number.
.macro DRAW_STATE (%cell)
	move	$a0, %cell
	jal	rend_cell
.end_macro

# COUNT(label): add 1 to a counter word. The operation counters behind the
# panel's complexity bound (srch_pops, srch_scans, srch_sifts). Uses $k0, which
# nothing else in this program touches.
.macro COUNT (%lab)
	lw	$k0, %lab
	addiu	$k0, $k0, 1
	sw	$k0, %lab
.end_macro

# The trace build's graph-size hook: the demo calls srch_graph itself.
.macro TRACE_GRAPH
.end_macro

# Measurement-only hooks: nothing to do in the demo.
.macro TRACE_EXPAND (%cell)
.end_macro

.macro TRACE_PATH
.end_macro

# Pause for %ms milliseconds (immediate). Not used by the demo's frame loop:
# MARS holds its memory lock for the whole sleep, which can deadlock the
# keyboard tool when keys are typed fast (see demo_wait in demo.asm).
.macro SLEEP (%ms)
	li	$v0, 32
	li	$a0, %ms
	syscall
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
