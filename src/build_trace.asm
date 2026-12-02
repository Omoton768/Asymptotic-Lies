# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# build_trace.asm: the correctness build's macros (trace.asm and the
# trace_*.asm variants). Before the summary line, the hooks print
#   e <cell>   each expanded cell, in expansion order
#   p <cell>   each path cell, start to goal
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

# COUNT(label): add 1 to an operation counter (uses $k0).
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

.macro STEP_LOOP (%lab)
.end_macro

# TRACE_UNMAP(dst, src): dst = the row-major cell number of layout index src
# (packed builds). UNMAP_CELL comes from layout_rowmajor.asm or layout_morton.asm.
.macro TRACE_UNMAP (%dst, %src)
	UNMAP_CELL (%dst, %src)
.end_macro

# GUARD_LT(reg, limit, code): check a packing or capacity limit on every traced
# run. If reg >= limit (unsigned), print "G<code>" on its own line and exit with
# code 3. limit must be an immediate of at most 0x7FFF (MARS rejects larger
# sltiu immediates). It uses $k1 and writes $v0 and $a0 only on failure.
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
