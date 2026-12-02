# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# deque.asm
#
# Ring-buffer deque, the 0-1 BFS frontier.
# Labels start with dq_ (all files share one namespace). A .data section here
# must end in .text, or code after the .include silently goes into .data.
#
# Entries are fr_buf[dq_head .. dq_tail-1] (data.asm), indices mod 4096.
# push puts a cell on the front if its step cost (a2) is 0 and on the back
# otherwise, so with 0/1 costs cells pop in distance order, like a heap but
# at O(1) per operation.
# Interface: see queue.asm. The routines are leaves and clobber only $t0-$t1.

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
	lw	$t0, dq_tail		# nonzero cost: push on the back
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
