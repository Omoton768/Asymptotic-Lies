# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# layout_rowmajor.asm: row-major cell layout for search_packed.asm (index =
# r*32 + c, like terrain[]). Macros only, so it emits nothing. Include it
# after variant_*.asm and before measure_main.asm.
#
# layout_morton.asm defines the same macros, so either one can be included.
# MAP_CELL turns a row-major cell into a layout index and UNMAP_CELL goes back,
# NB_* give a neighbor's index, and CELL_RC gives an index's row and column.
# t1, t2 are scratch (only Morton uses them). dst or rdst may be src, but:
#   MAP_CELL    dst, t1, t2 all different; t1, t2 not src
#   NB_*        t1, t2 not src
#   CELL_RC     rdst, cdst, t1 all different; cdst, t1 not src
#   UNMAP_CELL  uses only dst and $k1 (TRACE_UNMAP calls it with the rest live)
# No bounds check: the outer ring is always wall, so the search never asks
# for an off-grid neighbor.

.macro MAP_CELL (%dst, %src, %t1, %t2)
	move	%dst, %src
.end_macro

.macro UNMAP_CELL (%dst, %src)
	move	%dst, %src
.end_macro

.macro NB_UP (%dst, %src, %t1, %t2)
	addiu	%dst, %src, -32
.end_macro

.macro NB_DOWN (%dst, %src, %t1, %t2)
	addiu	%dst, %src, 32
.end_macro

.macro NB_LEFT (%dst, %src, %t1, %t2)
	addiu	%dst, %src, -1
.end_macro

.macro NB_RIGHT (%dst, %src, %t1, %t2)
	addiu	%dst, %src, 1
.end_macro

# Column first, so rdst can be src.
.macro CELL_RC (%rdst, %cdst, %src, %t1)
	andi	%cdst, %src, 31
	srl	%rdst, %src, 5
.end_macro
