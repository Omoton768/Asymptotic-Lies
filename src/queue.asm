# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# queue.asm: ring-buffer queue (BFS frontier). Explicit head and tail.
# Module rules: prefix every label with q_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Buffer lives in data.asm (fr_buf, one word per entry; q_head, q_tail).
# Invariant: the entries waiting are fr_buf[q_head .. q_tail-1], oldest first,
# indices wrapping at 4096 (& RING_MASK). head == tail means empty.
# BFS never puts a cell in twice, so at most 900 entries are ever live.
#
# Frontier interface (same for queue, stack, heap, deque):
#   init()                                   reset
#   push(a0 = cell, a1 = priority, a2 = step cost)   the queue ignores a1, a2
#   pop() -> v0 = cell, or -1 when empty
# All three are leaves and clobber only $t0-$t1 (and $v0 for pop).

	.text

q_init:
	sw	$zero, q_head
	sw	$zero, q_tail
	jr	$ra

q_push:
	lw	$t0, q_tail
	sll	$t1, $t0, 2
	sw	$a0, fr_buf($t1)	# write at the tail
	addiu	$t0, $t0, 1
	andi	$t0, $t0, RING_MASK	# wrap 4096 -> 0
	sw	$t0, q_tail
	jr	$ra

q_pop:
	lw	$t0, q_head
	lw	$t1, q_tail
	beq	$t0, $t1, q_empty
	sll	$t1, $t0, 2
	lw	$v0, fr_buf($t1)	# oldest entry
	addiu	$t0, $t0, 1
	andi	$t0, $t0, RING_MASK
	sw	$t0, q_head
	jr	$ra
q_empty:
	li	$v0, -1
	jr	$ra
