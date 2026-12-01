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

# Print the final path as "p <cell>" lines.
.macro TRACE_PATH
	jal	srch_print_path
.end_macro

.macro SLEEP (%ms)
.end_macro
