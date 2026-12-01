# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# deque.asm: double-ended queue (0-1 BFS frontier).
# Module rules: prefix every label with dq_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Buffer lives in data.asm (fr_buf, one word per entry; dq_head, dq_tail).
# Invariant: entries are fr_buf[dq_head .. dq_tail-1], wrapping at 4096.
#
# 0-1 BFS: a step that costs 0 keeps the same distance, so the cell goes on
# the FRONT; a step that costs 1 goes on the BACK. The deque then always holds
# at most two distance values, d at the front and d+1 at the back, which is
# the same order a heap would produce, for O(1) per operation instead of
# O(log n). Interface: see queue.asm; push uses a2 = step cost.

	.text

dq_init:
	sw	$zero, dq_head
	sw	$zero, dq_tail
	jr	$ra

dq_push:
	bnez	$a2, dq_back
	lw	$t0, dq_head		# cost 0: push on the front
	addiu	$t0, $t0, -1
	andi	$t0, $t0, RING_MASK	# 0 - 1 wraps to 4095
	sw	$t0, dq_head
	sll	$t1, $t0, 2
	sw	$a0, fr_buf($t1)
	jr	$ra
dq_back:
	lw	$t0, dq_tail		# cost 1: push on the back
	sll	$t1, $t0, 2
	sw	$a0, fr_buf($t1)
	addiu	$t0, $t0, 1
	andi	$t0, $t0, RING_MASK
	sw	$t0, dq_tail
	jr	$ra

dq_pop:
	lw	$t0, dq_head
	lw	$t1, dq_tail
	beq	$t0, $t1, dq_empty
	sll	$t1, $t0, 2
	lw	$v0, fr_buf($t1)	# front entry
	addiu	$t0, $t0, 1
	andi	$t0, $t0, RING_MASK
	sw	$t0, dq_head
	jr	$ra
dq_empty:
	li	$v0, -1
	jr	$ra
