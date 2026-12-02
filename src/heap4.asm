# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# heap4.asm: 4-ary min-heap, one 32-bit word per entry, laid out so the four
# children of an entry share one 16-byte cache line. Interchangeable with
# heap.asm (same interface, same pop order). Dijkstra, A* and Greedy use it in
# the rung 3 builds; Greedy keeps it in rungs 4-6 (see variants.md).
# Module rules: prefix every label with heap4_ or h4_ (all included files
# share one label namespace). This file's .data section ends in .text, or the
# code after its .include would land in the data segment with no error.
#
# One word per entry, compared unsigned (sltu):
#
#   key = (priority << 22) | (seq << 10) | cell
#          bits 31..22        bits 21..10   bits 9..0
#
# priority 0..1023, seq = push counter 0..4095 (heap4_init resets it), cell
# 0..1023. Comparing two keys compares priority first, then seq. No two
# entries share a seq, so the cell bits never decide anything, and the order is
# exactly heap.asm's (priority << 12) | seq: Python's heapq on (priority,
# counter, cell). Every key is unique, so any correct min-heap pops them in the
# same order, and the search expands the same cells as it does with heap.asm.
#
# Field limits: a 32x32 grid with a wall border has at most E = 3480 moves, so
# a search pushes at most E + 1 = 3481 entries and seq fits in 12 bits. A
# priority can pass 1023 (a long corridor of cost-9 cells, say), so the trace
# build checks both fields on every push (GUARD_LT codes 41 and 42) and stops
# instead of packing a wrong key. On the repo mazes the largest priority
# pushed is 266 (A* on perfect) and the most pushes in one search 568
# (Dijkstra on empty), per ref_search.push_stats.
#
# Heap property: key[parent(i)] < key[i], parent(i) = (i - 1) >> 2,
# children 4i+1 .. 4i+4. It promises the smallest key is at index 0; it does
# NOT keep siblings or levels sorted. Lazy deletion as in heap.asm: a cell
# whose g improves is pushed again, and the search skips the stale entry when
# it is popped.
#
# Layout. A = fr_buf rounded up to a multiple of 16 (a cache-line boundary),
# base = A + 12, entry i at base + 4i. Then the children 4i+1 .. 4i+4 of entry
# i are the four words at A + 16(i+1): exactly aligned block i+1. The root is
# the last word of block 0, so every sift-down step reads the four children it
# compares from one cache line (4-word blocks, as in every cache we measure).
#
#   block 0           block 1           block 2           block 3
#   [ -  -  S  e0 ]   [ e1 e2 e3 e4 ]   [ e5 e6 e7 e8 ]   [ e9 ...
#
# S, at base - 4, is a sentinel key 0: entry -1, the root's parent when
# (i - 1) >> 2 is an arithmetic shift. No key is below 0, so sift-up stops at
# the root without testing for it. heap4_init writes S at the start of every
# search, because fr_buf holds whatever was there last (the maze loader reads
# the file into it, so it starts with the wall row's -1s); push and pop never
# write it.
#
# Capacity: fr_buf is word-aligned, so A <= fr_buf + 12. Every entry is one
# push and seq < 4096, so i <= 4095, and the last entry ends by
# base + 16384 <= fr_buf + 16408: inside fr_buf's 32768 bytes.
#
# Address arithmetic. With k = A - A/4 + 8 (heap4_k, set by heap4_init), for
# the entry at address h = base + 4i:
#   parent's address       ((h >> 4) << 2) + k  =  base + 4((i - 1) >> 2)
#   first child's address  (h - k) << 2         =  A + 16(i + 1)
# Why: h >> 4 = A/16 + floor((i + 3)/4) = A/16 + ((i - 1) >> 2) + 1, and
# h - k = A/4 + 4 + 4i. So a sift step moves from address to address and
# never needs the index i.
# Interface: see queue.asm. Leaves; clobber $t0-$t9 (and $v0 for pop).

	.data
	.align 4			# the four words share one cache line
heap4_base:	.word 0		# address of entry 0 (A + 12)
heap4_size:	.word 0		# entries in the heap
heap4_seq:	.word 0		# push counter: breaks priority ties first-in-first-out
heap4_k:	.word 0		# address constant k (see above)
	.text

# heap4_init(): empty the heap, reset the push counter, place the base and
# write the sentinel. Runs in search_init, before the measured loop.
heap4_init:
	la	$t0, fr_buf
	addiu	$t0, $t0, 15
	li	$t1, -16
	and	$t0, $t0, $t1		# t0 = A = fr_buf rounded up to a multiple of 16
	sw	$zero, 8($t0)		# S = 0 at A + 8 = base - 4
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

# heap4_push(a0 = cell, a1 = priority; a2 = step cost, unused): the new key
# starts in a hole at slot size and sifts up: while the parent's key is
# larger, the parent moves down into the hole (no swaps).
heap4_push:
	la	$t9, heap4_base
	lw	$t2, 8($t9)		# t2 = seq
	GUARD_LT ($a1, 1024, 41)	# priority fits its 10 bits
	GUARD_LT ($t2, 4096, 42)	# seq fits its 12 bits
	sll	$t0, $a1, 22
	sll	$t1, $t2, 10
	or	$t0, $t0, $t1
	or	$t0, $t0, $a0		# t0 = key
	addiu	$t2, $t2, 1
	sw	$t2, 8($t9)
	lw	$t3, 4($t9)		# t3 = i = size, the new slot
	addiu	$t1, $t3, 1
	sw	$t1, 4($t9)
	lw	$t1, 0($t9)		# t1 = base
	lw	$t7, 12($t9)		# t7 = k
	sll	$t3, $t3, 2
	addu	$t3, $t3, $t1		# t3 = h = &entry[i], the hole
h4_up:
	srl	$t4, $t3, 4
	sll	$t4, $t4, 2
	addu	$t4, $t4, $t7		# t4 = &entry[parent] (S when the hole is the root)
	lw	$t5, 0($t4)		# key[parent]
	sltu	$t6, $t0, $t5
	beqz	$t6, h4_place		# parent < new key: heap property holds
	COUNT	(srch_sifts)		# the entry moves up one level
	sw	$t5, 0($t3)		# move the parent down into the hole
	move	$t3, $t4		# hole moves up to the parent
	j	h4_up
h4_place:
	sw	$t0, 0($t3)
	jr	$ra

# heap4_pop() -> v0 = cell with the smallest key, or -1 if empty.
# Take the root's cell, then sift the last entry's key x down from the root:
# while the smallest child of the hole is below x, that child moves up into
# the hole. With m = entries left and lim = &entry[m] (one past the last):
#   t1  lim - 12: all four children of a hole exist exactly when its first
#       child's address is below this (the fourth is then below lim)
#   t2  x      t3  the hole's first child      t4  the hole      t7  k
heap4_pop:
	la	$t9, heap4_base
	lw	$t0, 4($t9)		# t0 = size
	beqz	$t0, h4_empty
	addiu	$t0, $t0, -1		# t0 = m
	sw	$t0, 4($t9)
	lw	$t4, 0($t9)		# t4 = hole = &entry[0]
	lw	$t7, 12($t9)		# t7 = k
	lw	$v0, 0($t4)
	andi	$v0, $v0, 1023		# the answer: the root's cell
	sll	$t1, $t0, 2
	addu	$t1, $t1, $t4		# t1 = lim = &entry[m], the old last entry
	lw	$t2, 0($t1)		# t2 = x (when m = 0 it is the root itself, and the
					# loop below just writes it back: harmless)
	addiu	$t1, $t1, -12		# t1 = lim - 12
	addiu	$t3, $t4, 4		# t3 = &entry[1], the root's first child
	sltu	$t0, $t3, $t1
	beqz	$t0, h4_few		# fewer than four children
h4_down:				# the hole's four children: t3 .. t3+12, one line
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
	COUNT	(srch_sifts)		# x moves down one level
	sw	$t5, 0($t4)		# move the smallest child up into the hole
	addiu	$t6, $t6, 2		# its position 0..3 among the four:
	movn	$t0, $t6, $t9		#   2 + t6 if child 3 or 4 won, else t0
	sll	$t0, $t0, 2
	addu	$t4, $t3, $t0		# hole moves down to that child
	subu	$t3, $t4, $t7
	sll	$t3, $t3, 2		# t3 = (hole - k) << 2 = its first child
	sltu	$t0, $t3, $t1
	bnez	$t0, h4_down		# all four children exist
h4_few:					# 0 to 3 children: the ones below lim
	addiu	$t1, $t1, 12		# t1 = lim
	sltu	$t0, $t3, $t1
	beqz	$t0, h4_settle		# no children: the hole is a leaf
	lw	$t5, 0($t3)		# t5 = smallest key so far (first child)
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
	COUNT	(srch_sifts)		# x moves down one level
	sw	$t5, 0($t4)		# move the smallest child up into the hole
	move	$t4, $t0		# hole moves down to it, and that is a leaf: this
					# hole i lacks its 4th child, so 4i+4 >= m, and the
					# child c >= 4i+1 has its first at 4c+1 > 4i+4 >= m
h4_settle:
	sw	$t2, 0($t4)
	jr	$ra
h4_empty:
	li	$v0, -1
	jr	$ra
