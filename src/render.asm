# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# render.asm: everything that knows about pixels.
# Module rules: prefix every label with rend_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Display: 512x512 pixels, 1x1 units, one word (0x00RRGGBB) per pixel, row-major
# from imageBuffer = 0x10010000. One pixel row is 512*4 = 2048 bytes.
# A grid cell is a 13x13 pixel block: we paint the top-left 12x12 and leave a
# 1-pixel black line on its right and bottom, so the 32x32 grid fills the
# top-left 416x416. The rest is the panel (stats.asm): a 96-pixel column on the
# right and a 96-pixel strip along the bottom. The 96x96 corner they share holds
# a mini map of the pinned run (compare view, key v), 3x3 pixels per cell.
#
#   top-left pixel of cell i = imageBuffer + row*13*2048 + col*13*4
#                            = imageBuffer + row*CELL_ROW_BYTES + col*CELL_COL_BYTES
#   with row = i >> 5, col = i & 31
#
# Never read the framebuffer to find out state. Redraw from the state arrays.
#
# Every pixel store makes MARS's Bitmap Display repaint, so redrawing all 1024
# cells (147,456 stores) on every reset or algorithm switch would bog MARS down.
# rend_cell therefore remembers the color it last drew in each cell
# (rend_shown, one word per cell; rend_shown_r for the mini map) and skips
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
rend_shown_r:	.space 4096	# same for the pinned mini map (compare view)
rend_tick:	.word 0		# 0, or a routine to call after every cell of a full
				# redraw (the demo's keyboard pump, so keys typed during
				# a long redraw aren't lost). A pointer, so this file
				# needs no input.asm label to assemble.
	.text

# REND_TOPLEFT: t0 = address of cell a0's top-left pixel. Uses $t1, $t2.
.macro REND_TOPLEFT
	srl	$t0, $a0, 5		# row
	li	$t1, CELL_ROW_BYTES
	mul	$t0, $t0, $t1
	andi	$t1, $a0, 31		# col
	li	$t2, CELL_COL_BYTES
	mul	$t1, $t1, $t2
	addu	$t0, $t0, $t1
	la	$t1, imageBuffer
	addu	$t0, $t0, $t1
.end_macro

# rend_cell_addr(a0 = cell 0..1023) -> v0 = address of its top-left pixel.
# Leaf. Same math as rend_draw_cell; used by the t_corners test.
rend_cell_addr:
	REND_TOPLEFT
	move	$v0, $t0
	jr	$ra

# draw_cell: rend_draw_cell(a0 = cell index 0-1023, a1 = color 0x00RRGGBB).
# Leaf. Clobbers $t0-$t2 only. Exactly 144 stores (12x12), no loads.
rend_draw_cell:
	REND_TOPLEFT
	li	$t2, 12			# 12 pixel rows
rend_dc_row:
	sw	$a1, 0($t0)
	sw	$a1, 4($t0)
	sw	$a1, 8($t0)
	sw	$a1, 12($t0)
	sw	$a1, 16($t0)
	sw	$a1, 20($t0)
	sw	$a1, 24($t0)
	sw	$a1, 28($t0)
	sw	$a1, 32($t0)
	sw	$a1, 36($t0)
	sw	$a1, 40($t0)
	sw	$a1, 44($t0)
	addiu	$t0, $t0, 2048		# next pixel row
	addiu	$t2, $t2, -1
	bnez	$t2, rend_dc_row
	jr	$ra

# rend_draw_frame(a0 = cell, a1 = color): a 2-pixel ring just inside the
# cell's 12x12 (the cursor). The cell no longer shows its plain color, so its
# rend_shown entry is cleared. Leaf. Clobbers $t0-$t2. 80 stores.
# rend_draw_ring(a0 = cell, a1 = color): the same ring without touching
# rend_shown (rend_cell_unring uses it to paint the cursor back out).
rend_draw_frame:
	la	$t0, rend_shown
	sll	$t1, $a0, 2
	addu	$t0, $t0, $t1
	sw	$zero, 0($t0)		# forget it, so the next rend_cell redraws it
rend_draw_ring:
	REND_TOPLEFT
	li	$t2, 12
rend_fr_tb:				# pixel rows 0, 1, 10 and 11, all 12 pixels
	sw	$a1, 0($t0)
	sw	$a1, 2048($t0)
	sw	$a1, 20480($t0)
	sw	$a1, 22528($t0)
	addiu	$t0, $t0, 4
	addiu	$t2, $t2, -1
	bnez	$t2, rend_fr_tb
	addiu	$t0, $t0, -48		# back to the top-left pixel
	addiu	$t0, $t0, 4096		# start at pixel row 2
	li	$t2, 8
rend_fr_side:				# pixel columns 0, 1, 10 and 11, rows 2..9
	sw	$a1, 0($t0)
	sw	$a1, 4($t0)
	sw	$a1, 40($t0)
	sw	$a1, 44($t0)
	addiu	$t0, $t0, 2048
	addiu	$t2, $t2, -1
	bnez	$t2, rend_fr_side
	jr	$ra

# rend_draw_cell_mini(a0 = cell, a1 = color): the cell in the pinned mini map,
# a 3x3 block at x = 416 + col*3, y = 416 + row*3. Leaf. Clobbers $t0-$t1.
#   address = imageBuffer + MINI_BASE + row*3*2048 + col*3*4
rend_draw_cell_mini:
	srl	$t0, $a0, 5		# row
	sll	$t1, $t0, 12
	sll	$t0, $t0, 11
	addu	$t0, $t0, $t1		# row * 6144
	andi	$t1, $a0, 31		# col
	sll	$t1, $t1, 2
	addu	$t0, $t0, $t1
	sll	$t1, $t1, 1
	addu	$t0, $t0, $t1		# + col * 12
	la	$t1, imageBuffer
	addu	$t0, $t0, $t1
	li	$t1, MINI_BASE
	addu	$t0, $t0, $t1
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
# rend_cell_unring(a0 = cell): the same for the cell the cursor just left:
# paints only where the cursor ring was.
# Leaf (ends by jumping into the draw routine held in $t9, or returning if the
# cell already shows that color). Clobbers $t0-$t5, $t8, $t9 and $a1.
# Priority: start, goal, wall, path, expanded, frontier, unvisited.
rend_cell:
	la	$t9, rend_draw_cell
	la	$t8, rend_shown
	j	rend_c_start
rend_cell_unring:			# the cursor left this cell: only its ring
	la	$t9, rend_draw_ring	# needs repainting (80 stores, not 144),
	la	$t8, rend_shown		# since the inside never changed under it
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
	lw	$t9, rend_tick		# let the demo collect keys
	beqz	$t9, rend_dm_next
	jalr	$t9
rend_dm_next:
	addiu	$s0, $s0, 1
	slti	$t0, $s0, NCELLS
	bnez	$t0, rend_dm_loop
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# rend_draw_pinned(): copy the current run into the mini map, cell by cell,
# by redrawing every cell from the state arrays there (never by reading pixels).
rend_draw_pinned:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$s0, 0
rend_dp_loop:
	move	$a0, $s0
	jal	rend_cell_right
	lw	$t9, rend_tick
	beqz	$t9, rend_dp_next
	jalr	$t9
rend_dp_next:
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

# rend_fill_rect(a0 = x, a1 = y, a2 = width, a3 = height, t9 = color): fill a
# rectangle of pixels. Leaf. Clobbers $t0-$t4.
rend_fill_rect:
	la	$t0, imageBuffer
	sll	$t1, $a1, 11		# y * 2048
	addu	$t0, $t0, $t1
	sll	$t1, $a0, 2		# x * 4
	addu	$t0, $t0, $t1		# top-left pixel
	move	$t2, $a3		# rows left
rend_fl_row:
	move	$t3, $a2		# pixels left in this row
	move	$t4, $t0
rend_fl_px:
	sw	$t9, 0($t4)
	addiu	$t4, $t4, 4
	addiu	$t3, $t3, -1
	bnez	$t3, rend_fl_px
	addiu	$t0, $t0, 2048
	addiu	$t2, $t2, -1
	bnez	$t2, rend_fl_row
	jr	$ra

# rend_panel_fill(): paint everything that isn't a cell: the panel (right
# column and bottom strip) in COL_PANEL, and the black line on the right and
# bottom of every cell. Called once at startup: pixels from an earlier run
# survive re-assembling.
rend_panel_fill:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$t9, COL_PANEL
	li	$a0, GRID_PX		# right column: x 416..511, y 0..511
	li	$a1, 0
	li	$a2, 96
	li	$a3, 512
	jal	rend_fill_rect
	li	$a0, 0			# bottom strip: x 0..415, y 416..511
	li	$a1, GRID_PX
	li	$a2, GRID_PX
	li	$a3, 96
	jal	rend_fill_rect
	li	$s0, 12			# lines at 12, 25, ..., 415
rend_pf_line:
	li	$t9, 0
	li	$a0, 0			# horizontal: y = s0
	move	$a1, $s0
	li	$a2, GRID_PX
	li	$a3, 1
	jal	rend_fill_rect
	move	$a0, $s0		# vertical: x = s0
	li	$a1, 0
	li	$a2, 1
	li	$a3, GRID_PX
	jal	rend_fill_rect
	addiu	$s0, $s0, 13
	slti	$t0, $s0, GRID_PX
	bnez	$t0, rend_pf_line
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra
