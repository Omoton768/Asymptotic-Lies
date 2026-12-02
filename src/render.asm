# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# render.asm
#
# Draws the grid, the cursor, the mini map and the panel background, always from
# the state arrays (never by reading pixels back). Labels start with rend_ since
# included files share one namespace. The .data section must end in .text, or
# the code after this file's .include lands in the data segment with no error.
#
# Bitmap Display: 512x512, 1x1 units, base 0x10010000 (imageBuffer), 2048 bytes
# per pixel row. The grid fills the top-left 352x352 and the panel the rest.
# A cell is 11x11: a painted 10x10 plus a black line on its right and bottom.

	.data
# Cell colors by state, indexed by terrain weight 0..9 (heavier is browner).
rend_pal_open:	 .word 0x60778F, 0x2E3952, 0x3F4150, 0x47464F, 0x4F4A4E, 0x584E4D, 0x60524C, 0x68574B, 0x715B4A, 0x795F49
rend_pal_front:	 .word 0x60D7C4, 0x2ECCA4, 0x3FBD95, 0x47B58D, 0x4FAE86, 0x58A67E, 0x609F77, 0x68976F, 0x719068, 0x798860
rend_pal_closed: .word 0x7A94CC, 0x5665B0, 0x60669F, 0x656797, 0x6A688E, 0x706986, 0x75697D, 0x7A6A75, 0x7F6B6C, 0x846B64
rend_mark:	.word 0		# 0, or a saved terrain copy: walls open in it are
				# the player's and draw in COL_MYWALL. A pointer so
				# this file assembles without game.asm.

# Every pixel store makes MARS repaint the Bitmap Display, so rend_cell skips a
# cell whose rend_shown entry already matches. 0 means unknown, so no cell color
# may be 0. After a Reset of the Bitmap Display mid-run, assemble and run again.
rend_shown:	.space 4096	# color last drawn in each grid cell
rend_shown_r:	.space 4096	# same for the mini map
rend_tick:	.word 0		# 0, or a routine to call after each cell of a full
				# redraw (the demo's key pump, so keys aren't lost).
				# A pointer so this file assembles without input.asm.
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

# rend_cell_addr(a0 = cell): v0 = address of the cell's top-left pixel. Leaf,
# clobbers $t0-$t2. Used by the t_corners test.
rend_cell_addr:
	REND_TOPLEFT
	move	$v0, $t0
	jr	$ra

# draw_cell: rend_draw_cell(a0 = cell, a1 = color) paints the cell's 10x10.
# Leaf, clobbers $t0-$t2.
rend_draw_cell:
	REND_TOPLEFT
	li	$t2, 10			# 10 pixel rows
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
	addiu	$t0, $t0, 2048		# next pixel row
	addiu	$t2, $t2, -1
	bnez	$t2, rend_dc_row
	jr	$ra

# rend_draw_frame(a0 = cell, a1 = color): draw the cursor, a 2-pixel ring inside
# the cell's 10x10, and zero its rend_shown entry so rend_cell repaints it.
# rend_draw_ring skips the rend_shown part. Leaf, clobbers $t0-$t2.
rend_draw_frame:
	la	$t0, rend_shown
	sll	$t1, $a0, 2
	addu	$t0, $t0, $t1
	sw	$zero, 0($t0)
rend_draw_ring:
	REND_TOPLEFT
	li	$t2, 10
rend_fr_tb:				# pixel rows 0, 1, 8 and 9
	sw	$a1, 0($t0)
	sw	$a1, 2048($t0)
	sw	$a1, 16384($t0)
	sw	$a1, 18432($t0)
	addiu	$t0, $t0, 4
	addiu	$t2, $t2, -1
	bnez	$t2, rend_fr_tb
	addiu	$t0, $t0, -40		# back to the top-left pixel
	addiu	$t0, $t0, 4096		# start at pixel row 2
	li	$t2, 6
rend_fr_side:				# pixel columns 0, 1, 8 and 9, rows 2..7
	sw	$a1, 0($t0)
	sw	$a1, 4($t0)
	sw	$a1, 32($t0)
	sw	$a1, 36($t0)
	addiu	$t0, $t0, 2048
	addiu	$t2, $t2, -1
	bnez	$t2, rend_fr_side
	jr	$ra

# rend_draw_cell_mini(a0 = cell, a1 = color): paint the cell's 3x3 block in the
# mini map at (MINI_X + col*3, MINI_Y + row*3). Leaf, clobbers $t0-$t1.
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

# rend_cell(a0 = cell): draw the cell in its state's color unless rend_shown
# says it already shows it. rend_cell_right draws in the mini map instead, and
# rend_cell_unring repaints only the cursor ring (64 stores, not 100). Priority:
# start, goal, wall, path, expanded, frontier, unvisited. Row and column 31 are
# never drawn. Leaf (ends by jumping to $t9); clobbers $t0-$t5, $t8, $t9, $a1.
rend_cell:
	la	$t9, rend_draw_cell
	la	$t8, rend_shown
	j	rend_c_start
rend_cell_unring:
	la	$t9, rend_draw_ring
	la	$t8, rend_shown
	j	rend_c_start
rend_cell_right:
	la	$t9, rend_draw_cell_mini
	la	$t8, rend_shown_r
rend_c_start:
	srl	$t0, $a0, 5
	li	$t1, 31
	beq	$t0, $t1, rend_c_same
	andi	$t0, $a0, 31
	beq	$t0, $t1, rend_c_same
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
	lw	$t3, rend_mark		# game round: was it open originally?
	beqz	$t3, rend_c_emit
	addu	$t3, $t3, $t1
	lw	$t3, 0($t3)
	bltz	$t3, rend_c_emit	# an original wall
	li	$a1, COL_MYWALL		# a wall the player added
	j	rend_c_emit
rend_c_open:
	lbu	$t3, closed($a0)	# 1 expanded, 2 on the final path
	li	$t4, 2
	bne	$t3, $t4, rend_c_weight
	li	$a1, COL_PATH
	j	rend_c_emit
rend_c_weight:
	slti	$t4, $t2, 10
	bnez	$t4, rend_c_state
	li	$t2, 9			# clamp weight to the palette
rend_c_state:
	sll	$t2, $t2, 2
	beqz	$t3, rend_c_notclosed
	lw	$a1, rend_pal_closed($t2)
	j	rend_c_emit
rend_c_notclosed:
	lw	$t5, gscore($t1)
	li	$t4, INF
	beq	$t5, $t4, rend_c_unseen
	lw	$a1, rend_pal_front($t2)	# reached, not expanded: frontier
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

# rend_draw_maze(): redraw all 1024 cells from state (non-leaf).
rend_draw_maze:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$s0, 0
rend_dm_loop:
	move	$a0, $s0
	jal	rend_cell
	lw	$t9, rend_tick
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

# rend_draw_pinned(): redraw the current run into the mini map (non-leaf).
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

# rend_clear_pinned(): blank the mini map to the panel color (non-leaf).
rend_clear_pinned:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$s0, 0
rend_cp_loop:
	sll	$t0, $s0, 2
	lw	$t1, rend_shown_r($t0)
	beqz	$t1, rend_cp_next	# already blank or never drawn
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
# rectangle. Width and height must be at least 1. Leaf, clobbers $t0-$t4.
rend_fill_rect:
	la	$t0, imageBuffer
	sll	$t1, $a1, 11
	addu	$t0, $t0, $t1
	sll	$t1, $a0, 2
	addu	$t0, $t0, $t1		# top-left pixel
	move	$t2, $a3		# rows left
rend_fl_row:
	move	$t3, $a2		# pixels left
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

# rend_panel_fill(): paint the panel in COL_PANEL and the black grid lines
# (non-leaf). Call it once at startup, since pixels from an earlier run survive
# re-assembling.
rend_panel_fill:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	li	$t9, COL_PANEL
	li	$a0, GRID_VIS		# right: x 341..511 (column 31 is panel too)
	li	$a1, 0
	li	$a2, 171
	li	$a3, 512
	jal	rend_fill_rect
	li	$a0, 0			# bottom: x 0..340, y 341..511
	li	$a1, GRID_VIS
	li	$a2, GRID_VIS
	li	$a3, 171
	jal	rend_fill_rect
	li	$s0, 10			# lines at 10, 21, ..., 340
rend_pf_line:
	li	$t9, 0
	li	$a0, 0			# horizontal: y = s0
	move	$a1, $s0
	li	$a2, GRID_VIS
	li	$a3, 1
	jal	rend_fill_rect
	move	$a0, $s0		# vertical: x = s0
	li	$a1, 0
	li	$a2, 1
	li	$a3, GRID_VIS
	jal	rend_fill_rect
	addiu	$s0, $s0, CELL_PX
	slti	$t0, $s0, GRID_VIS
	bnez	$t0, rend_pf_line
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra
