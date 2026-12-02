# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# queue.asm
#
# Ring-buffer queue, the BFS frontier.
# Labels start with q_ (all files share one namespace). A .data section here
# must end in .text, or code after the .include silently goes into .data.
#
# Every frontier module has this interface:
#   init()   empty the frontier
#   push()   a0 = cell, a1 = priority, a2 = step cost
#   pop()    v0 = next cell, or -1 when empty
# The queue ignores a1 and a2. Its routines are leaves and clobber only $t0-$t1.
#
# Entries are fr_buf[q_head .. q_tail-1] (data.asm), oldest first, indices
# mod 4096. BFS pushes each cell at most once, so the ring never fills.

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
	andi	$t0, $t0, RING_MASK	# wrap 4096 to 0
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
