# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# render.asm: everything that knows about pixels.
# Module rules: prefix every label with rend_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Display: 512x256 pixels, 1x1 units, one word (0x00RRGGBB) per pixel, row-major
# from imageBuffer = 0x10010000. One pixel row is 512*4 = 2048 bytes.
# A grid cell is an 8x8 pixel block, so the 32x32 grid fills the left 256x256.
# The right 256x256 is the side panel: stats and legend text on top
# (stats.asm), and in its bottom-left 128x128 a mini map of the pinned run
# (compare view, key v): 4x4 pixels per cell, the top-left 3x3 painted.
# We paint the top-left 7x7 of each block and leave a 1-pixel black line.
#
#   top-left pixel of cell i = imageBuffer + row*8*2048 + col*8*4
#                            = imageBuffer + (row << 14) + (col << 5)
#   with row = i >> 5, col = i & 31
#
# Never read the framebuffer to find out state. Redraw from the state arrays.
#
# Every pixel store makes MARS's Bitmap Display repaint, so redrawing all 1024
# cells (50,176 stores) on every reset or algorithm switch can bog MARS down.
# rend_cell therefore remembers the color it last drew in each cell
# (rend_shown, one word per cell; rend_shown_r for the right half) and skips
# cells that already show the right color. That is our own record of what we
# drew, not a read of the framebuffer. 0 means "unknown": no cell color is 0,
# so at startup every cell gets drawn once. If you press Reset on the Bitmap
# Display while the demo runs, Assemble and Run again to repaint everything.

	.data
# Cell colors by state, indexed by terrain weight 0..9 (heavier = browner).
# Base colors match the Quant Guild reference: unvisited slate, frontier teal,
# expanded indigo. Weight 0 (0-1 grids only) is tinted pale blue.
rend_pal_open:	 .word 0x60778F, 0x2E3952, 0x3F4150, 0x47464F, 0x4F4A4E, 0x584E4D, 0x60524C, 0x68574B, 0x715B4A, 0x795F49
rend_pal_front:	 .word 0x60D7C4, 0x2ECCA4, 0x3FBD95, 0x47B58D, 0x4FAE86, 0x58A67E, 0x609F77, 0x68976F, 0x719068, 0x798860
rend_pal_closed: .word 0x7A94CC, 0x5665B0, 0x60669F, 0x656797, 0x6A688E, 0x706986, 0x75697D, 0x7A6A75, 0x7F6B6C, 0x846B64
rend_mark:	.word 0		# 0, or the address of a saved terrain copy: walls that are
				# open there are drawn in COL_MYWALL (the game's added walls).
				# A pointer, so this file needs no game.asm label to assemble.
rend_shown:	.space 4096	# color last drawn in each left-half cell (0 = unknown)
rend_shown_r:	.space 4096	# same for the right half (compare view)
	.text

# rend_cell_addr(a0 = cell 0..1023) -> v0 = address of its top-left pixel.
# Leaf. Same math as rend_draw_cell; used by the t_corners test.
rend_cell_addr:
	srl	$t0, $a0, 5		# row
	sll	$t0, $t0, 14		# row * 8 pixel rows * 2048 bytes
	andi	$t1, $a0, 31		# col
	sll	$t1, $t1, 5		# col * 8 pixels * 4 bytes
	addu	$v0, $t0, $t1
	la	$t1, imageBuffer
	addu	$v0, $v0, $t1
	jr	$ra

# draw_cell: rend_draw_cell(a0 = cell index 0-1023, a1 = color 0x00RRGGBB).
# Leaf. Clobbers $t0-$t2 only. Exactly 49 stores (7x7), no loads.
rend_draw_cell:
	srl	$t0, $a0, 5
	sll	$t0, $t0, 14
	andi	$t1, $a0, 31
	sll	$t1, $t1, 5
	addu	$t0, $t0, $t1
	la	$t1, imageBuffer
	addu	$t0, $t0, $t1		# t0 = top-left pixel
	li	$t2, 7			# 7 pixel rows
rend_dc_row:
	sw	$a1, 0($t0)
	sw	$a1, 4($t0)
	sw	$a1, 8($t0)
	sw	$a1, 12($t0)
	sw	$a1, 16($t0)
	sw	$a1, 20($t0)
	sw	$a1, 24($t0)
	addiu	$t0, $t0, 2048		# next pixel row
	addiu	$t2, $t2, -1
	bnez	$t2, rend_dc_row
	jr	$ra

# rend_draw_frame(a0 = cell, a1 = color): outline of the 7x7 (edit cursor).
# Leaf. Clobbers $t0-$t2. 24 stores.
rend_draw_frame:
	srl	$t0, $a0, 5
	sll	$t0, $t0, 14
	andi	$t1, $a0, 31
	sll	$t1, $t1, 5
	addu	$t0, $t0, $t1
	la	$t1, imageBuffer
	addu	$t0, $t0, $t1
	li	$t2, 7
rend_fr_top:				# top row and bottom row (6 rows down = 12288 bytes)
	sw	$a1, 0($t0)
	sw	$a1, 12288($t0)
	addiu	$t0, $t0, 4
	addiu	$t2, $t2, -1
	bnez	$t2, rend_fr_top
	addiu	$t0, $t0, -28		# back to the top-left pixel
	addiu	$t0, $t0, 2048		# start at pixel row 1
	li	$t2, 5
rend_fr_side:				# left and right columns, rows 1..5
	sw	$a1, 0($t0)
	sw	$a1, 24($t0)
	addiu	$t0, $t0, 2048
	addiu	$t2, $t2, -1
	bnez	$t2, rend_fr_side
	sll	$t0, $a0, 2		# the cell no longer shows its plain color:
	sw	$zero, rend_shown($t0)	# forget it, so the next rend_cell redraws it
	jr	$ra

# rend_draw_cell_mini(a0 = cell, a1 = color): the cell in the pinned mini map,
# a 3x3 block at x = 256 + col*4, y = 128 + row*4. Leaf. Clobbers $t0-$t1.
#   address = imageBuffer + (128 + row*4)*2048 + (256 + col*4)*4
#           = imageBuffer + 0x40000 + 1024 + (row << 13) + (col << 4)
rend_draw_cell_mini:
	srl	$t0, $a0, 5
	sll	$t0, $t0, 13
	andi	$t1, $a0, 31
	sll	$t1, $t1, 4
	addu	$t0, $t0, $t1
	la	$t1, imageBuffer
	addu	$t0, $t0, $t1
	lui	$t1, 4			# 0x40000 = 128 pixel rows down
	addu	$t0, $t0, $t1
	addiu	$t0, $t0, 1024		# 256 pixels right
	sw	$a1, 0($t0)
	sw	$a1, 4($t0)
	sw	$a1, 8($t0)
	sw	$a1, 2048($t0)
	sw	$a1, 2052($t0)
	sw	$a1, 2056($t0)
	sw	$a1, 4096($t0)
	sw	$a1, 4100($t0)
	sw	$a1, 4104($t0)
	jr	$ra

# rend_cell(a0 = cell): pick the cell's color from the state arrays, draw it.
# rend_cell_right(a0 = cell): the same, drawn in the pinned mini map.
# Leaf (ends by jumping into the draw routine held in $t9, or returning if the
# cell already shows that color). Clobbers $t0-$t5, $t8, $t9 and $a1.
# Priority: start, goal, wall, path, expanded, frontier, unvisited.
rend_cell:
	la	$t9, rend_draw_cell
	la	$t8, rend_shown
	j	rend_c_start
rend_cell_right:
	la	$t9, rend_draw_cell_mini
	la	$t8, rend_shown_r
rend_c_start:
	lw	$t0, maze_start
	bne	$a0, $t0, rend_c_goal
	li	$a1, COL_START
	j	rend_c_emit
rend_c_goal:
	lw	$t0, maze_goal
	bne	$a0, $t0, rend_c_terrain
	li	$a1, COL_GOAL
	j	rend_c_emit
rend_c_terrain:
	sll	$t1, $a0, 2
	lw	$t2, terrain($t1)
	bgez	$t2, rend_c_open
	li	$a1, COL_WALL
	lw	$t3, rend_mark		# game round: was this cell open originally?
	beqz	$t3, rend_c_emit
	addu	$t3, $t3, $t1
	lw	$t3, 0($t3)
	bltz	$t3, rend_c_emit	# an original wall
	li	$a1, COL_MYWALL		# a wall the player added
	j	rend_c_emit
rend_c_open:
	lbu	$t3, closed($a0)
	li	$t4, 2
	bne	$t3, $t4, rend_c_weight
	li	$a1, COL_PATH
	j	rend_c_emit
rend_c_weight:
	slti	$t4, $t2, 10
	bnez	$t4, rend_c_state
	li	$t2, 9			# clamp weight to the palette
rend_c_state:
	sll	$t2, $t2, 2		# palette offset = weight * 4
	beqz	$t3, rend_c_notclosed
	lw	$a1, rend_pal_closed($t2)
	j	rend_c_emit
rend_c_notclosed:
	lw	$t5, gscore($t1)
	li	$t4, INF
	beq	$t5, $t4, rend_c_unseen
	lw	$a1, rend_pal_front($t2)	# reached but not expanded: frontier
	j	rend_c_emit
rend_c_unseen:
	lw	$a1, rend_pal_open($t2)
rend_c_emit:				# draw only if the cell shows something else
	sll	$t1, $a0, 2
	addu	$t1, $t1, $t8
	lw	$t0, 0($t1)
	beq	$t0, $a1, rend_c_same
	sw	$a1, 0($t1)
	jr	$t9
rend_c_same:
	jr	$ra

# rend_draw_maze(): redraw all 1024 cells from state. Non-leaf.
rend_draw_maze:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$s0, 0
rend_dm_loop:
	move	$a0, $s0
	jal	rend_cell
	addiu	$s0, $s0, 1
	slti	$t0, $s0, NCELLS
	bnez	$t0, rend_dm_loop
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# rend_draw_pinned(): copy the current run into the right half, cell by cell,
# by redrawing every cell from the state arrays there (never by reading pixels).
rend_draw_pinned:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$s0, 0
rend_dp_loop:
	move	$a0, $s0
	jal	rend_cell_right
	addiu	$s0, $s0, 1
	slti	$t0, $s0, NCELLS
	bnez	$t0, rend_dp_loop
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# rend_clear_pinned(): blank the mini map (panel background).
rend_clear_pinned:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$s0, 0
rend_cp_loop:
	sll	$t0, $s0, 2
	lw	$t1, rend_shown_r($t0)
	beqz	$t1, rend_cp_next	# already black (or never drawn)
	sw	$zero, rend_shown_r($t0)
	move	$a0, $s0
	li	$a1, COL_PANEL
	jal	rend_draw_cell_mini
rend_cp_next:
	addiu	$s0, $s0, 1
	slti	$t0, $s0, NCELLS
	bnez	$t0, rend_cp_loop
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# rend_panel_fill(): paint the whole right half (x 256..511) the panel color.
# Called once at startup: pixels from an earlier run survive re-assembling.
rend_panel_fill:
	la	$t0, imageBuffer
	addiu	$t0, $t0, 1024		# x = 256
	li	$t1, COL_PANEL
	li	$t2, 256		# pixel rows
rend_pf_row:
	li	$t3, 64			# 256 pixels, 4 per pass
	move	$t4, $t0
rend_pf_px:
	sw	$t1, 0($t4)
	sw	$t1, 4($t4)
	sw	$t1, 8($t4)
	sw	$t1, 12($t4)
	addiu	$t4, $t4, 16
	addiu	$t3, $t3, -1
	bnez	$t3, rend_pf_px
	addiu	$t0, $t0, 2048
	addiu	$t2, $t2, -1
	bnez	$t2, rend_pf_row
	jr	$ra
