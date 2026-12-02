# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# stack.asm
#
# Array stack, the DFS frontier.
# Labels start with stk_ (all files share one namespace). A .data section here
# must end in .text, or code after the .include silently goes into .data.
#
# Entries are fr_buf[0 .. stk_top-1] (data.asm), newest on top. DFS can push a
# cell more than once, but a search makes at most 1 + 4*900 pushes, so the
# buffer never fills.
# Interface: see queue.asm. The routines are leaves and clobber only $t0-$t1.

	.text

stk_init:
	sw	$zero, stk_top
	jr	$ra

stk_push:
	lw	$t0, stk_top
	sll	$t1, $t0, 2
	sw	$a0, fr_buf($t1)	# write above the current top
	addiu	$t0, $t0, 1
	sw	$t0, stk_top
	jr	$ra

stk_pop:
	lw	$t0, stk_top
	beqz	$t0, stk_empty
	addiu	$t0, $t0, -1
	sw	$t0, stk_top
	sll	$t1, $t0, 2
	lw	$v0, fr_buf($t1)	# newest entry
	jr	$ra
stk_empty:
	li	$v0, -1
	jr	$ra
