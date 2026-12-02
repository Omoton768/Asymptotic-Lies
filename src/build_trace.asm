# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# build_trace.asm: same macro names as build_measure.asm, but the trace hooks
# print. Used by trace.asm, which the harness runs to check correctness:
#   e <cell>   one line per expanded cell, in expansion order
#   p <cell>   one line per path cell, start to goal
# Printing costs instructions, so never measure with this build.

.macro DRAW_STATE (%cell)
.end_macro

# Print "e <cell>\n". %cell must not be $a0 or $v0 (pass an $s register).
.macro TRACE_EXPAND (%cell)
	li	$v0, 11
	li	$a0, 101		# 'e'
	syscall
	li	$a0, 32			# ' '
	syscall
	move	$a0, %cell
	li	$v0, 1
	syscall
	li	$v0, 11
	li	$a0, 10			# '\n'
	syscall
.end_macro

# COUNT(label): add 1 to an operation counter (srch_pops, srch_scans,
# srch_sifts). The harness checks pops + scans + sifts against the bound.
.macro COUNT (%lab)
	lw	$k0, %lab
	addiu	$k0, $k0, 1
	sw	$k0, %lab
.end_macro

# Count the maze's open cells and moves (V, E) for the summary line.
.macro TRACE_GRAPH
	jal	srch_graph
.end_macro

# Print the final path as "p <cell>" lines.
.macro TRACE_PATH
	jal	srch_print_path
.end_macro

.macro SLEEP (%ms)
.end_macro

# STEP_LOOP(label): only the batched measurement build (build_batch.asm) has a
# body. Everywhere else a step returns after one expansion.
.macro STEP_LOOP (%lab)
.end_macro

# TRACE_UNMAP(dst, src): cell index in the build's memory layout -> row-major
# cell number, for the packed-cell builds (search_packed.asm). UNMAP_CELL comes
# from the layout file (layout_rowmajor.asm or layout_morton.asm).
.macro TRACE_UNMAP (%dst, %src)
	UNMAP_CELL (%dst, %src)
.end_macro

# GUARD_LT(reg, limit, code): stop with "GUARD FAILED <code>" (exit code 3) if
# reg >= limit, compared unsigned. Checks packing and capacity limits (the
# 4-ary heap's 11-bit fields, a Dial bucket's capacity) on every traced run.
# Uses $k1. Clobbers $v0 and $a0 only on the failure path, which exits.
.macro GUARD_LT (%reg, %limit, %code)
	sltiu	$k1, %reg, %limit
	bnez	$k1, guard_ok
	li	$v0, 11
	li	$a0, 10
	syscall
	li	$a0, 71			# 'G'
	syscall
	li	$v0, 1
	li	$a0, %code
	syscall
	li	$v0, 11
	li	$a0, 10
	syscall
	li	$v0, 17			# exit with code 3
	li	$a0, 3
	syscall
guard_ok:
.end_macro
