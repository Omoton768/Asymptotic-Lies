# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# dial.asm: Dial's bucket queue, the Dijkstra and A* frontier of the Dial
# builds. It pops in heap.asm's order (lowest priority first, FIFO among
# equals), so every stat but srch_sifts (0 here) matches the heap build.
# Labels start with dial_, and the .data section must end in .text (or code
# after the .include lands in the data segment).
#
# Costs are 0..9, so every push lands in [cur, cur + 10], cur being the last
# priority popped. (For A* that needs every cost >= 1, since one move changes
# h by exactly 1; search_init turns h off otherwise.) That's 11 values, so 16
# buckets (priority & 15) never mix two priorities. Greedy can't use this: its
# priority (h alone) can go down.
#
# Bucket b is fr_buf + 2048*b, 1024 halfword cell numbers. A bucket gets each
# cell at most once between resets (a re-push lowers the cell's priority), so
# it holds at most 900, one per interior cell. The trace build guards the
# window and this limit (GUARD 51, 52).
# Interface: see queue.asm. All three are leaves and clobber only $t0-$t9
# (and $v0 for pop).

# Offsets from dial_head, so one base register reaches all of it. They must
# match the .data layout.
.eqv DIAL_TAIL		64		# dial_tail - dial_head
.eqv DIAL_CUR		128		# dial_cur - dial_head
.eqv DIAL_TOTAL		132		# dial_total - dial_head

	.data
	.align 4			# 16-byte cache line boundary
dial_head:	.word 0:16		# head[b]: slot of the oldest entry
dial_tail:	.word 0:16		# tail[b]: one past the newest entry; 0 = empty
dial_cur:	.word -1		# full priority being drained; -1 until the first push
dial_total:	.word 0			# entries in all buckets
	.text

# dial_init(): empty all buckets, zero the total, cur = -1.
dial_init:
	la	$t9, dial_head
	move	$t0, $t9
	li	$t1, 16
dial_i_loop:
	sw	$zero, 0($t0)		# head[b] = 0
	sw	$zero, DIAL_TAIL($t0)	# tail[b] = 0
	addiu	$t0, $t0, 4
	addiu	$t1, $t1, -1
	bnez	$t1, dial_i_loop
	li	$t0, -1
	sw	$t0, DIAL_CUR($t9)
	sw	$zero, DIAL_TOTAL($t9)
	jr	$ra

# dial_push(a0 = cell, a1 = priority, a2 unused): append a0 to bucket a1 & 15.
dial_push:
	la	$t9, dial_head
	lw	$t0, DIAL_CUR($t9)	# t0 = cur
	bltz	$t0, dial_first		# first push (the start)
dial_p_check:
	subu	$t1, $a1, $t0
	GUARD_LT ($t1, 16, 51)		# cur <= priority <= cur + 15 (unsigned)
	sll	$t2, $a1, 2
	andi	$t2, $t2, 60		# t2 = 4*b, b = priority & 15
	addu	$t3, $t9, $t2		# t3 = &head[b]
	lw	$t4, DIAL_TAIL($t3)	# t4 = tail[b]
	GUARD_LT ($t4, 1024, 52)	# bucket b has a free slot
	sll	$t5, $t2, 9		# 2048*b
	sll	$t6, $t4, 1		# 2 bytes per entry
	addu	$t5, $t5, $t6
	sh	$a0, fr_buf($t5)	# append at the tail
	addiu	$t4, $t4, 1
	sw	$t4, DIAL_TAIL($t3)
	lw	$t0, DIAL_TOTAL($t9)
	addiu	$t0, $t0, 1
	sw	$t0, DIAL_TOTAL($t9)
	jr	$ra
dial_first:
	move	$t0, $a1		# cur = the start's priority
	sw	$a1, DIAL_CUR($t9)
	j	dial_p_check

# dial_pop(): v0 = oldest cell at the lowest waiting priority, -1 if empty.
dial_pop:
	la	$t9, dial_head
	lw	$t0, DIAL_TOTAL($t9)
	beqz	$t0, dial_empty
	addiu	$t0, $t0, -1
	sw	$t0, DIAL_TOTAL($t9)
	lw	$t1, DIAL_CUR($t9)	# t1 = cur
	sll	$t2, $t1, 2
	andi	$t2, $t2, 60		# t2 = 4*b, b = cur & 15
	addu	$t3, $t9, $t2		# t3 = &head[b]
	lw	$t5, DIAL_TAIL($t3)	# t5 = tail[b]
	beqz	$t5, dial_scan		# cur's bucket is empty, scan up
dial_take:
	lw	$t4, 0($t3)		# t4 = head[b]
	sll	$t6, $t2, 9		# 2048*b
	sll	$t7, $t4, 1
	addu	$t6, $t6, $t7
	lhu	$v0, fr_buf($t6)	# the oldest entry
	addiu	$t4, $t4, 1
	beq	$t4, $t5, dial_drained
	sw	$t4, 0($t3)
	jr	$ra
dial_drained:
	sw	$zero, 0($t3)		# took the last entry: head = tail = 0
	sw	$zero, DIAL_TAIL($t3)
	jr	$ra
# total > 0 and every entry is in [cur, cur + 10], so this stops within 10
# steps, at the lowest priority waiting.
dial_scan:
	addiu	$t1, $t1, 1		# cur++
	sll	$t2, $t1, 2
	andi	$t2, $t2, 60
	addu	$t3, $t9, $t2
	lw	$t5, DIAL_TAIL($t3)
	beqz	$t5, dial_scan
	sw	$t1, DIAL_CUR($t9)
	j	dial_take
dial_empty:
	li	$v0, -1
	jr	$ra
