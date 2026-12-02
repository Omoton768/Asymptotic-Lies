# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# heap4.asm: 4-ary min-heap frontier, a drop-in for heap.asm that keeps each
# entry's four children in one 16-byte cache line.
# Labels use heap4_ or h4_ (one shared namespace). The .data part must end in
# .text, or code after the .include lands in the data segment with no error.
#
#   key = (priority << 22) | (seq << 10) | cell    one word, compared unsigned
# seq counts pushes, so pops come out in heap.asm's order (priority, then seq).
# The trace build stops if priority >= 1024 or seq >= 4096 (GUARD_LT 41, 42).
# seq can't get there (at most 3481 pushes on a 32x32 maze), but priority can.
#
# Heap order: key[parent(i)] < key[i], children 4i+1 .. 4i+4. Lazy deletion:
# an improved cell is pushed again, and the search skips the stale copy.
#
# Layout: A = fr_buf rounded up to 16, base = A + 12, entry i at base + 4i, so
# the children of entry i fill the aligned block at A + 16(i + 1):
#   [ -  -  S  e0 ]   [ e1 e2 e3 e4 ]   [ e5 e6 e7 e8 ]   ...
# S at base - 4 is a sentinel key 0, so sift-up stops at the root with no
# index check. heap4_init rewrites it every search (the maze loader uses fr_buf
# too). Up to 4096 entries (seq < 4096) end by fr_buf + 16408, inside its 32768
# bytes.
#
# k = A - A/4 + 8 lets the sift loops work on addresses only. For h = &entry[i]:
#   parent       ((h >> 4) << 2) + k  =  base + 4((i - 1) >> 2)
#   first child  (h - k) << 2         =  A + 16(i + 1)

	.data
	.align 4			# all four words in one cache line
heap4_base:	.word 0		# &entry[0] = A + 12
heap4_size:	.word 0		# entries in the heap
heap4_seq:	.word 0		# push counter
heap4_k:	.word 0		# constant k
	.text

# heap4_init(): empties the heap, sets base and k, and writes the sentinel.
# It's a leaf and clobbers $t0-$t9.
heap4_init:
	la	$t0, fr_buf
	addiu	$t0, $t0, 15
	li	$t1, -16
	and	$t0, $t0, $t1		# t0 = A
	sw	$zero, 8($t0)		# S = 0 at base - 4
	la	$t9, heap4_base
	addiu	$t1, $t0, 12
	sw	$t1, 0($t9)		# base = A + 12
	sw	$zero, 4($t9)		# size = 0
	sw	$zero, 8($t9)		# seq = 0
	srl	$t1, $t0, 2
	subu	$t1, $t0, $t1
	addiu	$t1, $t1, 8
	sw	$t1, 12($t9)		# k = A - A/4 + 8
	jr	$ra

# heap4_push(a0 = cell, a1 = priority; a2 unused): adds the cell. It's a leaf
# and clobbers $t0-$t9. Sift-up moves each larger parent down into the hole.
heap4_push:
	la	$t9, heap4_base
	lw	$t2, 8($t9)		# t2 = seq
	GUARD_LT ($a1, 1024, 41)
	GUARD_LT ($t2, 4096, 42)
	sll	$t0, $a1, 22
	sll	$t1, $t2, 10
	or	$t0, $t0, $t1
	or	$t0, $t0, $a0		# t0 = key
	addiu	$t2, $t2, 1
	sw	$t2, 8($t9)
	lw	$t3, 4($t9)		# t3 = i = size
	addiu	$t1, $t3, 1
	sw	$t1, 4($t9)
	lw	$t1, 0($t9)		# t1 = base
	lw	$t7, 12($t9)		# t7 = k
	sll	$t3, $t3, 2
	addu	$t3, $t3, $t1		# t3 = h = &entry[i], the hole
h4_up:
	srl	$t4, $t3, 4
	sll	$t4, $t4, 2
	addu	$t4, $t4, $t7		# t4 = &entry[parent]
	lw	$t5, 0($t4)
	sltu	$t6, $t0, $t5
	beqz	$t6, h4_place		# parent is smaller, so stop
	COUNT	(srch_sifts)
	sw	$t5, 0($t3)		# parent moves down into the hole
	move	$t3, $t4		# hole moves up to the parent
	j	h4_up
h4_place:
	sw	$t0, 0($t3)
	jr	$ra

# heap4_pop(): returns v0 = the cell with the smallest key, or -1 if empty.
# It's a leaf and clobbers $t0-$t9. The last key x sifts down from the root.
heap4_pop:
	la	$t9, heap4_base
	lw	$t0, 4($t9)		# t0 = size
	beqz	$t0, h4_empty
	addiu	$t0, $t0, -1		# t0 = m = entries left
	sw	$t0, 4($t9)
	lw	$t4, 0($t9)		# t4 = hole = &entry[0]
	lw	$t7, 12($t9)		# t7 = k
	lw	$v0, 0($t4)
	andi	$v0, $v0, 1023		# v0 = the root's cell
	sll	$t1, $t0, 2
	addu	$t1, $t1, $t4		# t1 = lim = &entry[m]
	lw	$t2, 0($t1)		# t2 = x (if m = 0, the root itself)
	addiu	$t1, $t1, -12		# t1 = lim - 12 (4 children iff t3 < t1)
	addiu	$t3, $t4, 4		# t3 = the root's first child
	sltu	$t0, $t3, $t1
	beqz	$t0, h4_few		# fewer than four children
h4_down:				# the four children, t3 .. t3+12
	lw	$t5, 0($t3)
	lw	$t6, 4($t3)
	lw	$t8, 8($t3)
	lw	$t9, 12($t3)
	sltu	$t0, $t6, $t5		# t0 = 1 if child 2 < child 1
	movn	$t5, $t6, $t0		# t5 = min(child 1, child 2)
	sltu	$t6, $t9, $t8		# t6 = 1 if child 4 < child 3
	movn	$t8, $t9, $t6		# t8 = min(child 3, child 4)
	sltu	$t9, $t8, $t5		# t9 = 1 if the smallest is child 3 or 4
	movn	$t5, $t8, $t9		# t5 = smallest of the four
	sltu	$t8, $t5, $t2
	beqz	$t8, h4_settle		# x < every child: x goes in the hole
	COUNT	(srch_sifts)
	sw	$t5, 0($t4)		# smallest child moves up into the hole
	addiu	$t6, $t6, 2		# t6 = slot 2 or 3 (child 3 or 4)
	movn	$t0, $t6, $t9		# t0 = slot 0..3 of the smallest child
	sll	$t0, $t0, 2
	addu	$t4, $t3, $t0		# hole moves down to that child
	subu	$t3, $t4, $t7
	sll	$t3, $t3, 2		# t3 = its first child
	sltu	$t0, $t3, $t1
	bnez	$t0, h4_down		# all four children exist
h4_few:					# 0 to 3 children, all below lim
	addiu	$t1, $t1, 12		# t1 = lim
	sltu	$t0, $t3, $t1
	beqz	$t0, h4_settle		# no children: the hole is a leaf
	lw	$t5, 0($t3)		# t5 = smallest so far (first child)
	move	$t0, $t3		# t0 = its address
	addiu	$t6, $t3, 4		# t6 = next child
h4_more:
	sltu	$t8, $t6, $t1
	beqz	$t8, h4_last		# no more children
	lw	$t9, 0($t6)
	sltu	$t8, $t9, $t5
	movn	$t5, $t9, $t8		# keep the smaller key
	movn	$t0, $t6, $t8		# and where it is
	addiu	$t6, $t6, 4
	j	h4_more
h4_last:
	sltu	$t8, $t5, $t2
	beqz	$t8, h4_settle		# x < every child: x goes in the hole
	COUNT	(srch_sifts)
	sw	$t5, 0($t4)		# smallest child moves up into the hole
	move	$t4, $t0		# hole moves to child c, a leaf:
					# m <= 4i+4 < 4c+1 (i has no 4th child)
h4_settle:
	sw	$t2, 0($t4)
	jr	$ra
h4_empty:
	li	$v0, -1
	jr	$ra
