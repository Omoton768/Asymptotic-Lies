# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# build_demo.asm: the demo's macros and .eqv choices (definitions only, so it
# emits nothing). Every build_*.asm defines the same macro names.
# Macros are text substitution: never pass $a0 or $a1 as an argument to a
# body that writes them.

# The demo always uses the baseline layout and frontiers (see variant_base.asm).
.eqv DATA_PAD		0		# no padding between the per-cell arrays
.eqv FR_DIJ_INIT	heap_init	# Dijkstra and A*: binary heap
.eqv FR_DIJ_PUSH	heap_push
.eqv FR_DIJ_POP		heap_pop
.eqv FR_GRD_INIT	heap_init	# Greedy: binary heap
.eqv FR_GRD_PUSH	heap_push
.eqv FR_GRD_POP		heap_pop
.eqv DP_INIT		dp_init		# right/down DP: the full-table sweep
.eqv DP_STEP		dp_step

# DRAW_STATE(cell): redraw one cell from the state arrays. Assume it clobbers
# $t0-$t9, $a0-$a3 and $ra (it calls rend_cell). It's empty in the other
# builds, so a $t value kept across it breaks only the demo; use an $s register.
.macro DRAW_STATE (%cell)
	move	$a0, %cell
	jal	rend_cell
.end_macro

# COUNT(label): add 1 to an operation counter (srch_pops, srch_scans,
# srch_sifts). It uses $k0, which nothing else in the program touches.
.macro COUNT (%lab)
	lw	$k0, %lab
	addiu	$k0, $k0, 1
	sw	$k0, %lab
.end_macro

# Trace-build hooks, empty here (the demo calls srch_graph itself).
.macro TRACE_GRAPH
.end_macro

.macro TRACE_EXPAND (%cell)
.end_macro

.macro TRACE_PATH
.end_macro

# SLEEP(ms): pause for ms milliseconds (an immediate). The demo avoids it: a
# key typed while MARS sleeps can deadlock the keyboard tool (see demo_wait).
.macro SLEEP (%ms)
	li	$v0, 32
	li	$a0, %ms
	syscall
.end_macro

# The last three are empty here. STEP_LOOP has a body only in build_batch.asm,
# TRACE_UNMAP and GUARD_LT only in build_trace.asm.
.macro STEP_LOOP (%lab)
.end_macro

.macro TRACE_UNMAP (%dst, %src)
.end_macro

.macro GUARD_LT (%reg, %limit, %code)
.end_macro
