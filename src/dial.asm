# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# dial.asm: Dial's bucket queue, the Dijkstra and A* frontier of the Dial
# builds (variant_dialb.asm, variant_dial.asm and later rungs). It pops cells
# in exactly the order heap.asm does, with no heap.
# Module rules: prefix every label with dial_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Why buckets can replace the heap. Every cell costs 0..9, so expanding a cell
# popped at priority p pushes its neighbors at
#   Dijkstra  g + w          in [p, p + 9]
#   A*        g + w + h(n)   in [p, p + 10]: one move changes the Manhattan
#             distance by exactly 1, so f grows by w - 1 .. w + 1, and A* only
#             uses the heuristic when every cell costs at least 1 (search_init
#             turns it off otherwise, and A* is then Dijkstra).
# Nothing is ever pushed below the priority just popped, so the popped
# priority never goes down, and every entry waiting has a priority in
# [cur, cur + 10], where cur is the priority popped last. That window holds
# 11 values, fewer than 16, so with bucket = priority & 15 a bucket never
# holds two different priorities at once.
#
# Pop takes the oldest entry of the first non-empty bucket at or after cur:
# lowest priority first, first-in-first-out within one priority. That is the
# order of heap.asm's keys, (priority << 12) | push number, so the search pops
# the same cells in the same order, stale duplicates included: expanded, peak,
# path, pops and scans all match the heap build's. Nothing here sifts, so
# srch_sifts stays 0.
#
# Greedy must never use this: its priority is h alone, which drops as the
# search nears the goal, so the window above doesn't hold. The variants give
# Greedy a heap.
#
# Layout. Bucket b is fr_buf + 2048*b: 1024 halfword entries (a cell number
# fits in 16 bits), 8 per 16-byte cache line; 16 buckets fill fr_buf's 32 KB.
# The entries waiting in bucket b are slots head[b] .. tail[b]-1, oldest first.
#
# Invariants:
#   - every waiting entry has a priority in [dial_cur, dial_cur + 15]. The
#     trace build checks each push (GUARD 51).
#   - an empty bucket has head = tail = 0: pop resets both when it takes the
#     last entry. So tail[b] == 0 is the whole emptiness test, and a bucket is
#     always empty and reset before its slot is reused for priority + 16.
#   - dial_total = entries in all buckets, so pop sees an empty frontier
#     without scanning.
# Capacity: between two resets a bucket holds one priority, and a cell is
# pushed again only when its g strictly drops, which lowers its priority. So
# between resets a bucket gets each cell at most once: at most 900 entries
# (the open cells inside the wall border), under 1024. The trace build checks
# each push (GUARD 52).
#
# Cost: push O(1). Pop O(1) plus the scan for the next non-empty bucket, and
# since cur never moves back, all the scanning in one search adds up to
# (last priority popped - first priority popped). One pop moves cur up at
# most 10 times.
# Interface: see queue.asm. Leaves; clobber only $t0-$t9 (and $v0 for pop).

# Offsets of the words below from dial_head, so one base register reaches all
# of them. They must match the .data layout.
.eqv DIAL_TAIL		64		# dial_tail - dial_head
.eqv DIAL_CUR		128		# dial_cur - dial_head
.eqv DIAL_TOTAL		132		# dial_total - dial_head

	.data
	.align 4			# 16-byte cache line boundary
dial_head:	.word 0:16		# head[b]: slot of bucket b's oldest entry
dial_tail:	.word 0:16		# tail[b]: slot one past its newest entry; 0 = empty
dial_cur:	.word -1		# full priority of the bucket being drained; -1 until the first push
dial_total:	.word 0			# entries in all buckets
	.text

# dial_init(): every bucket empty, total 0, cur unknown until the first push.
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

# dial_push(a0 = cell, a1 = priority, a2 = step cost, unused): append the cell
# to bucket (priority & 15).
dial_push:
	la	$t9, dial_head
	lw	$t0, DIAL_CUR($t9)	# t0 = cur
	bltz	$t0, dial_first		# first push of the search (the start)
dial_p_check:
	subu	$t1, $a1, $t0
	GUARD_LT ($t1, 16, 51)		# cur <= priority <= cur + 15 (unsigned)
	sll	$t2, $a1, 2
	andi	$t2, $t2, 60		# t2 = 4*b, b = priority & 15
	addu	$t3, $t9, $t2		# t3 = &head[b]; tail[b] is DIAL_TAIL further
	lw	$t4, DIAL_TAIL($t3)	# t4 = tail[b]
	GUARD_LT ($t4, 1024, 52)	# bucket b has a free slot
	sll	$t5, $t2, 9		# 2048*b: bucket b's offset in fr_buf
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

# dial_pop() -> v0 = the oldest cell of the lowest non-empty bucket, or -1 if
# every bucket is empty.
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
	beqz	$t5, dial_scan		# cur's bucket is empty: look further up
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
