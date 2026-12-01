# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# stack.asm: stack (DFS frontier).
# Module rules: prefix every label with stk_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Buffer lives in data.asm (fr_buf, one word per entry; stk_top = count).
# Invariant: entries are fr_buf[0 .. stk_top-1], newest on top.
# DFS marks a cell visited when it is POPPED, so a cell can sit on the stack
# more than once; the search skips the stale copies. Still at most
# 1 + 4*900 pushes in total, well under 4096.
# Interface: see queue.asm. Leaves; clobber only $t0-$t1 (and $v0 for pop).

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
