# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# heap.asm: binary min-heap (Dijkstra, A* and Greedy frontier), array-backed,
# lazy deletion.
# Module rules: prefix every label with heap_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Buffer lives in data.asm: fr_buf holds 8-byte entries, entry i at
# fr_buf + 8*i = (key, cell). heap_size = number of entries.
#
#   key = (priority << 12) | seq
#
# seq counts pushes, so two entries with the same priority come out in the
# order they went in. That is exactly Python's heapq on (priority, counter,
# cell) tuples, so pop order matches the reference. Every key is unique, so
# any correct heap pops in the same order.
#
# Heap property: key[parent(i)] <= key[i], parent(i) = (i-1)/2,
# children 2i+1 and 2i+2. It promises the smallest key is at index 0; it does
# NOT keep siblings or levels sorted.
#
# Lazy deletion: when a cell's g improves we just push it again. The old entry
# stays in the heap; when it is popped later the search sees the cell is
# already closed and skips it. Cheaper than finding and fixing the old entry.
# Interface: see queue.asm. Leaves; clobber $t0-$t9 (and $v0 for pop).

	.text

heap_init:
	sw	$zero, heap_size
	sw	$zero, heap_seq
	jr	$ra

# heap_push(a0 = cell, a1 = priority): append at the end, then sift up.
heap_push:
	lw	$t0, heap_seq
	sll	$t1, $a1, 12
	or	$t1, $t1, $t0		# t1 = key
	addiu	$t0, $t0, 1
	sw	$t0, heap_seq
	lw	$t2, heap_size		# t2 = i = the new slot
	addiu	$t3, $t2, 1
	sw	$t3, heap_size
	la	$t9, fr_buf
heap_up:
	beqz	$t2, heap_place		# reached the root
	addiu	$t3, $t2, -1
	srl	$t3, $t3, 1		# t3 = p = (i-1)/2
	sll	$t4, $t3, 3
	addu	$t4, $t4, $t9		# t4 = &entry[p]
	lw	$t5, 0($t4)		# key[p]
	sltu	$t6, $t1, $t5
	beqz	$t6, heap_place		# parent <= new key: heap property holds
	COUNT	(srch_sifts)		# the entry moves up one level
	sll	$t7, $t2, 3
	addu	$t7, $t7, $t9		# t7 = &entry[i]
	sw	$t5, 0($t7)		# move the parent down into the hole
	lw	$t5, 4($t4)
	sw	$t5, 4($t7)
	move	$t2, $t3		# hole moves up to p
	j	heap_up
heap_place:
	sll	$t7, $t2, 3
	addu	$t7, $t7, $t9
	sw	$t1, 0($t7)
	sw	$a0, 4($t7)
	jr	$ra

# heap_pop() -> v0 = cell with the smallest key, or -1 if empty.
# Take the root, move the last entry into the hole and sift it down.
heap_pop:
	lw	$t0, heap_size
	beqz	$t0, heap_empty
	la	$t9, fr_buf
	lw	$v0, 4($t9)		# the answer: root's cell
	addiu	$t0, $t0, -1		# t0 = n = entries left
	sw	$t0, heap_size
	beqz	$t0, heap_done		# that was the only entry
	sll	$t1, $t0, 3
	addu	$t1, $t1, $t9
	lw	$t2, 0($t1)		# t2 = last key
	lw	$t3, 4($t1)		# t3 = last cell
	li	$t4, 0			# t4 = i = hole, starts at the root
heap_down:
	sll	$t5, $t4, 1
	addiu	$t5, $t5, 1		# t5 = c = left child
	slt	$t8, $t5, $t0
	beqz	$t8, heap_settle	# no children: the hole is a leaf
	sll	$t6, $t5, 3
	addu	$t6, $t6, $t9		# t6 = &entry[c]
	lw	$t7, 0($t6)		# t7 = key[c]
	addiu	$t8, $t5, 1
	slt	$t8, $t8, $t0
	beqz	$t8, heap_cmp		# no right child
	lw	$t1, 8($t6)		# key[c+1]
	sltu	$t8, $t1, $t7
	beqz	$t8, heap_cmp		# left child is the smaller one
	addiu	$t5, $t5, 1		# use the right child
	addiu	$t6, $t6, 8
	move	$t7, $t1
heap_cmp:
	sltu	$t8, $t7, $t2
	beqz	$t8, heap_settle	# smaller child >= last key: stop here
	COUNT	(srch_sifts)		# the entry moves down one level
	sll	$t1, $t4, 3
	addu	$t1, $t1, $t9		# &entry[i]
	sw	$t7, 0($t1)		# move the child up into the hole
	lw	$t8, 4($t6)
	sw	$t8, 4($t1)
	move	$t4, $t5		# hole moves down to c
	j	heap_down
heap_settle:
	sll	$t1, $t4, 3
	addu	$t1, $t1, $t9
	sw	$t2, 0($t1)
	sw	$t3, 4($t1)
heap_done:
	jr	$ra
heap_empty:
	li	$v0, -1
	jr	$ra
