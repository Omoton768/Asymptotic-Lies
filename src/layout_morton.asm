# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# layout_morton.asm: Morton (Z-order) cell layout for search_packed.asm, with the
# same macros and register rules as layout_rowmajor.asm.
#
# Index bits for cell (r, c), bit 9 down to bit 0: r4 c4 r3 c3 r2 c2 r1 c1 r0 c0
# Column bits are the even ones (mask 0x155), row bits the odd ones (0x2AA).
# So each aligned 2x2 square of cells fills one 16-byte block (pk_cells is
# .align 4), and half of all up/down neighbors share a block.
#
# To step one coordinate, fill the other one's bits with 1s (to add) or 0s (to
# subtract) so the carry or borrow runs through them, then put them back:
#     right = (((m | 0x2AA) + 1) & 0x155) | (m & 0x2AA)
#     left  = (((m & 0x155) - 1) & 0x155) | (m & 0x2AA)
#     down  = (((m | 0x155) + 1) & 0x2AA) | (m & 0x155)
#     up    = (((m & 0x2AA) - 1) & 0x2AA) | (m & 0x155)
# A step off the grid wraps, but the outer ring is wall so the search never asks.

# MAP_CELL spreads each coordinate's 5 bits to every other bit:
#     x = (x | x << 4) & 0x10F;  x = (x | x << 2) & 0x133;  x = (x | x << 1) & 0x155
.macro MAP_CELL (%dst, %src, %t1, %t2)
	andi	%t1, %src, 31		# t1 = column
	sll	%t2, %t1, 4
	or	%t1, %t1, %t2
	andi	%t1, %t1, 0x10F
	sll	%t2, %t1, 2
	or	%t1, %t1, %t2
	andi	%t1, %t1, 0x133
	sll	%t2, %t1, 1
	or	%t1, %t1, %t2
	andi	%t1, %t1, 0x155
	srl	%dst, %src, 5		# dst = row (src is not read again)
	sll	%t2, %dst, 4
	or	%dst, %dst, %t2
	andi	%dst, %dst, 0x10F
	sll	%t2, %dst, 2
	or	%dst, %dst, %t2
	andi	%dst, %dst, 0x133
	sll	%t2, %dst, 1
	or	%dst, %dst, %t2
	andi	%dst, %dst, 0x155
	sll	%dst, %dst, 1
	or	%dst, %dst, %t1
.end_macro

# UNMAP_CELL uses only dst and $k1. Three delta swaps (t = (x ^ x >> s) & mask;
# x ^= t ^ t << s) with s = 1, 2, 4 and masks 0x2222, 0x0C0C, 0x00F0 move the
# column bits to 0-7 and the row bits to 8-15.
.macro UNMAP_CELL (%dst, %src)
	move	%dst, %src
	srl	$k1, %dst, 1
	xor	$k1, $k1, %dst
	andi	$k1, $k1, 0x2222
	xor	%dst, %dst, $k1
	sll	$k1, $k1, 1
	xor	%dst, %dst, $k1
	srl	$k1, %dst, 2
	xor	$k1, $k1, %dst
	andi	$k1, $k1, 0x0C0C
	xor	%dst, %dst, $k1
	sll	$k1, $k1, 2
	xor	%dst, %dst, $k1
	srl	$k1, %dst, 4
	xor	$k1, $k1, %dst
	andi	$k1, $k1, 0x00F0
	xor	%dst, %dst, $k1
	sll	$k1, $k1, 4
	xor	%dst, %dst, $k1
	andi	$k1, %dst, 0xFF00	# row << 8
	srl	$k1, $k1, 3		# row << 5
	andi	%dst, %dst, 0x1F	# column (bits 5-7 are already 0)
	or	%dst, %dst, $k1
.end_macro

# Neighbor steps use the formulas at the top.
.macro NB_UP (%dst, %src, %t1, %t2)
	andi	%t1, %src, 0x2AA
	addiu	%t1, %t1, -1
	andi	%t1, %t1, 0x2AA
	andi	%t2, %src, 0x155
	or	%dst, %t1, %t2
.end_macro

.macro NB_DOWN (%dst, %src, %t1, %t2)
	ori	%t1, %src, 0x155
	addiu	%t1, %t1, 1
	andi	%t1, %t1, 0x2AA
	andi	%t2, %src, 0x155
	or	%dst, %t1, %t2
.end_macro

.macro NB_LEFT (%dst, %src, %t1, %t2)
	andi	%t1, %src, 0x155
	addiu	%t1, %t1, -1
	andi	%t1, %t1, 0x155
	andi	%t2, %src, 0x2AA
	or	%dst, %t1, %t2
.end_macro

.macro NB_RIGHT (%dst, %src, %t1, %t2)
	ori	%t1, %src, 0x2AA
	addiu	%t1, %t1, 1
	andi	%t1, %t1, 0x155
	andi	%t2, %src, 0x2AA
	or	%dst, %t1, %t2
.end_macro

# CELL_RC runs MAP_CELL's spread backwards on each coordinate:
#     x = (x | x >> 1) & 0x133;  x = (x | x >> 2) & 0x10F;  x = (x | x >> 4) & 0x1F
# Column first, so rdst can be src.
.macro CELL_RC (%rdst, %cdst, %src, %t1)
	andi	%cdst, %src, 0x155
	srl	%t1, %cdst, 1
	or	%cdst, %cdst, %t1
	andi	%cdst, %cdst, 0x133
	srl	%t1, %cdst, 2
	or	%cdst, %cdst, %t1
	andi	%cdst, %cdst, 0x10F
	srl	%t1, %cdst, 4
	or	%cdst, %cdst, %t1
	andi	%cdst, %cdst, 0x1F
	srl	%rdst, %src, 1		# row bits to the even positions
	andi	%rdst, %rdst, 0x155
	srl	%t1, %rdst, 1
	or	%rdst, %rdst, %t1
	andi	%rdst, %rdst, 0x133
	srl	%t1, %rdst, 2
	or	%rdst, %rdst, %t1
	andi	%rdst, %rdst, 0x10F
	srl	%t1, %rdst, 4
	or	%rdst, %rdst, %t1
	andi	%rdst, %rdst, 0x1F
.end_macro
