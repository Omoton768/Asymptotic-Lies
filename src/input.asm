# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# input.asm: keyboard MMIO. Demo build only.
# Module rules: prefix every label with in_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Check the ready bit (0xFFFF0000, bit 0) before reading 0xFFFF0004. Reading
# clears the bit; reading without checking returns the old key again.
# Only typed characters arrive: no arrow keys, no mouse.
# poll_key (non-blocking), key dispatch, edit-mode cursor.
#
# Keys (shown in the stats panel too):
#   1-7 algorithm (BFS, DFS, Dijkstra, A*, Greedy, 0-1 BFS, DP)   space run/pause
#   n step   r reset   + / - speed   t toggle 4-way / right+down moves
#   c clear walls+weights   g random weights   m random maze   e edit mode
#   v pin this run to the right half (compare view)
#   l or L next layout (built in; the last one is custom.bin if it exists)
#   S save src/mazes/custom.bin   W append to results.csv
#   h start / end a stump-the-search round (see game.asm)   q quit
# Edit mode (e to enter/leave): w a s d move the cursor, x toggle wall,
#   0-9 set the cell's cost, b put the start here, g put the goal here.
#   Paint: p = paint walls, o = paint open cells. While a brush is on, every
#   cell the cursor moves onto gets painted (press the same key again to stop);
#   a digit switches the brush to that cost.
#   Keys edit mode doesn't use fall through to the normal ones.
# During a game round only these work: w a s d move, x add or take back a
# wall, space run, n step, r reset, + / - speed, l next layout (new round),
# h end the round, q quit.
#
# in_dispatch only decides WHAT should happen and returns an ACT_* code;
# demo.asm's main owns the run state and carries it out. Edits to the maze
# itself (terrain, start, goal) happen here, then ACT_MAZE tells main.

	.data
in_edit:	.word 0		# 1 = edit mode is on
in_cursor:	.word 33	# cell under the edit cursor (row 1, col 1)
in_brush:	.word -2	# paint brush: -2 off, -1 wall, 0..9 cost
in_kq_head:	.word 0		# typed keys waiting to be handled: a 16-byte ring
in_kq_tail:	.word 0
in_kq:		.space 16
	.text

# Why keys go through a queue: MARS 4.5's keyboard tool can deadlock. When a
# key is typed, the tool (on the GUI thread) locks itself and then waits for
# MARS's memory lock; when the program reads the receiver data register, the
# simulator holds the memory lock and then waits for the tool's lock. If a key
# is typed while an earlier one is still unread, those two can wait on each
# other forever and MARS freezes. So: never hold the memory lock for long (the
# demo waits with a clock loop instead of syscall 32, which holds it for the
# whole sleep), and pull each key out the moment it arrives (in_pump runs
# constantly while the demo waits), keeping it in in_kq until main wants it.

# in_pump(): if a key is waiting in the MMIO receiver, move it into in_kq.
# Leaf. Clobbers $t0-$t5.
in_pump:
	lui	$t0, MMIO_HI
	lw	$t1, 0($t0)		# receiver control: ready bit
	andi	$t1, $t1, 1
	beqz	$t1, in_pump_done
	lw	$t2, 4($t0)		# receiver data; reading clears the ready bit
	andi	$t2, $t2, 0xFF
	lw	$t3, in_kq_tail
	addiu	$t4, $t3, 1
	andi	$t4, $t4, 15
	lw	$t5, in_kq_head
	beq	$t4, $t5, in_pump_done	# queue full: drop the key
	sb	$t2, in_kq($t3)
	sw	$t4, in_kq_tail
in_pump_done:
	jr	$ra

# in_poll() -> v0 = next typed character, or -1 if none is waiting.
in_poll:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	in_pump
	lw	$t0, in_kq_head
	lw	$t1, in_kq_tail
	li	$v0, -1
	beq	$t0, $t1, in_poll_done
	lbu	$v0, in_kq($t0)
	addiu	$t0, $t0, 1
	andi	$t0, $t0, 15
	sw	$t0, in_kq_head
in_poll_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# in_dispatch(a0 = key) -> v0 = ACT_* action, v1 = argument.
in_dispatch:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	move	$s0, $a0
	li	$v1, 0
	lw	$t0, gm_on
	bnez	$t0, in_game
	lw	$t0, in_edit
	beqz	$t0, in_global

	# ---- edit mode ----
	li	$a0, -32
	li	$t1, 119		# 'w'
	beq	$s0, $t1, in_move
	li	$a0, 32
	li	$t1, 115		# 's'
	beq	$s0, $t1, in_move
	li	$a0, -1
	li	$t1, 97			# 'a'
	beq	$s0, $t1, in_move
	li	$a0, 1
	li	$t1, 100		# 'd'
	beq	$s0, $t1, in_move
	li	$t1, 120		# 'x'
	beq	$s0, $t1, in_wall
	li	$t1, 98			# 'b'
	beq	$s0, $t1, in_start
	li	$t1, 103		# 'g'
	beq	$s0, $t1, in_goal
	li	$t1, 101		# 'e'
	beq	$s0, $t1, in_leave
	li	$t1, 112		# 'p'
	beq	$s0, $t1, in_paint_wall
	li	$t1, 111		# 'o'
	beq	$s0, $t1, in_paint_open
	addiu	$t1, $s0, -48		# '0'..'9' -> 0..9
	sltiu	$t2, $t1, 10
	bnez	$t2, in_weight
	# anything else: treat as a normal key

in_global:
	addiu	$t1, $s0, -49		# '1'..'7' -> algorithm 0..6
	sltiu	$t2, $t1, NALGOS
	beqz	$t2, in_g_keys
	move	$v1, $t1
	li	$v0, ACT_ALGO
	j	in_done
in_g_keys:
	li	$v0, ACT_RUN
	li	$t1, 32			# space
	beq	$s0, $t1, in_done
	li	$v0, ACT_STEP
	li	$t1, 110		# 'n'
	beq	$s0, $t1, in_done
	li	$v0, ACT_RESET
	li	$t1, 114		# 'r'
	beq	$s0, $t1, in_done
	li	$v0, ACT_FASTER
	li	$t1, 43			# '+'
	beq	$s0, $t1, in_done
	li	$t1, 61			# '=' (same key, no shift)
	beq	$s0, $t1, in_done
	li	$v0, ACT_SLOWER
	li	$t1, 45			# '-'
	beq	$s0, $t1, in_done
	li	$v0, ACT_MOVES
	li	$t1, 116		# 't'
	beq	$s0, $t1, in_done
	li	$v0, ACT_CLEAR
	li	$t1, 99			# 'c'
	beq	$s0, $t1, in_done
	li	$v0, ACT_SCATTER
	li	$t1, 103		# 'g'
	beq	$s0, $t1, in_done
	li	$v0, ACT_RANDMAZE
	li	$t1, 109		# 'm'
	beq	$s0, $t1, in_done
	li	$v0, ACT_LOAD
	li	$t1, 76			# 'L'
	beq	$s0, $t1, in_done
	li	$t1, 108		# 'l' works too
	beq	$s0, $t1, in_done
	li	$v0, ACT_SAVE
	li	$t1, 83			# 'S'
	beq	$s0, $t1, in_done
	li	$v0, ACT_RESULT
	li	$t1, 87			# 'W'
	beq	$s0, $t1, in_done
	li	$v0, ACT_QUIT
	li	$t1, 113		# 'q'
	beq	$s0, $t1, in_done
	li	$v0, ACT_PIN
	li	$t1, 118		# 'v'
	beq	$s0, $t1, in_done
	li	$v0, ACT_GAME
	li	$t1, 104		# 'h'
	beq	$s0, $t1, in_done
	li	$t1, 101		# 'e': enter edit mode
	bne	$s0, $t1, in_nothing
	li	$t1, 1
	sw	$t1, in_edit
	jal	in_draw_cursor
	li	$v0, ACT_EDIT
	j	in_done
in_nothing:
	li	$v0, ACT_NONE
	j	in_done

# ---- game round: a restricted key set ----
in_game:
	li	$a0, -32
	li	$t1, 119		# 'w'
	beq	$s0, $t1, in_move
	li	$a0, 32
	li	$t1, 115		# 's'
	beq	$s0, $t1, in_move
	li	$a0, -1
	li	$t1, 97			# 'a'
	beq	$s0, $t1, in_move
	li	$a0, 1
	li	$t1, 100		# 'd'
	beq	$s0, $t1, in_move
	li	$t1, 120		# 'x'
	beq	$s0, $t1, in_game_wall
	li	$v0, ACT_RUN
	li	$t1, 32			# space
	beq	$s0, $t1, in_done
	li	$v0, ACT_STEP
	li	$t1, 110		# 'n'
	beq	$s0, $t1, in_done
	li	$v0, ACT_RESET
	li	$t1, 114		# 'r'
	beq	$s0, $t1, in_done
	li	$v0, ACT_FASTER
	li	$t1, 43			# '+'
	beq	$s0, $t1, in_done
	li	$t1, 61			# '='
	beq	$s0, $t1, in_done
	li	$v0, ACT_SLOWER
	li	$t1, 45			# '-'
	beq	$s0, $t1, in_done
	li	$v0, ACT_GAME
	li	$t1, 104		# 'h': end the round
	beq	$s0, $t1, in_done
	li	$v0, ACT_LOAD		# 'l' / 'L': new round on the next layout
	li	$t1, 108
	beq	$s0, $t1, in_done
	li	$t1, 76
	beq	$s0, $t1, in_done
	li	$v0, ACT_QUIT
	li	$t1, 113		# 'q'
	beq	$s0, $t1, in_done
	j	in_nothing
in_game_wall:				# add a wall here, or take one of yours back
	lw	$a0, in_cursor
	jal	gm_toggle
	beqz	$v0, in_nothing		# not allowed (original wall, start, goal, no walls left)
	jal	st_draw_game		# walls-left counter changed
	j	in_edited

in_leave:				# leave edit mode; erase the cursor frame
	sw	$zero, in_edit
	li	$t0, -2
	sw	$t0, in_brush		# and put the brush down
	lw	$a0, in_cursor
	jal	rend_cell
	li	$v0, ACT_EDIT
	j	in_done

in_move:				# a0 = offset; stay inside the wall border
	lw	$t0, in_cursor
	addu	$t1, $t0, $a0
	sra	$t2, $t1, 5		# row 1..30
	addiu	$t2, $t2, -1
	sltiu	$t2, $t2, 30
	beqz	$t2, in_nothing
	andi	$t2, $t1, 31		# col 1..30
	addiu	$t2, $t2, -1
	sltiu	$t2, $t2, 30
	beqz	$t2, in_nothing
	sw	$t1, in_cursor
	move	$a0, $t0		# redraw the cell we left
	jal	rend_cell
	lw	$t0, in_brush
	li	$t1, -2
	bne	$t0, $t1, in_paint_here	# brush on: paint the cell we moved onto
	jal	in_draw_cursor
	j	in_nothing

in_paint_wall:				# p: wall brush on, or off if it already was
	li	$t1, WALL
	j	in_set_brush
in_paint_open:				# o: open (cost 1) brush on/off
	li	$t1, 1
in_set_brush:
	lw	$t0, in_brush
	bne	$t0, $t1, in_brush_on
	li	$t1, -2
	sw	$t1, in_brush		# same key again: stop painting
	j	in_nothing
in_brush_on:
	sw	$t1, in_brush
in_paint_here:				# paint the brush onto the cursor cell
	lw	$t0, in_cursor
	lw	$t1, maze_start		# never paint over start or goal
	beq	$t0, $t1, in_paint_skip
	lw	$t1, maze_goal
	beq	$t0, $t1, in_paint_skip
	lw	$t2, in_brush
	sll	$t1, $t0, 2
	lw	$t3, terrain($t1)
	beq	$t3, $t2, in_paint_skip	# already that: nothing changed
	sw	$t2, terrain($t1)
	j	in_edited
in_paint_skip:
	jal	in_draw_cursor
	j	in_nothing

in_wall:				# toggle wall (never on start or goal)
	lw	$t0, in_cursor
	lw	$t1, maze_start
	beq	$t0, $t1, in_nothing
	lw	$t1, maze_goal
	beq	$t0, $t1, in_nothing
	sll	$t1, $t0, 2
	lw	$t2, terrain($t1)
	li	$t3, WALL
	bltz	$t2, in_open
	sw	$t3, terrain($t1)	# open -> wall
	j	in_edited
in_open:
	li	$t3, 1
	sw	$t3, terrain($t1)	# wall -> open, cost 1
	j	in_edited

in_weight:				# t1 = 0..9: set this cell's cost (opens a wall)
	lw	$t0, in_cursor
	sll	$t2, $t0, 2
	sw	$t1, terrain($t2)
	lw	$t3, in_brush		# painting? the brush takes this cost
	li	$t4, -2
	beq	$t3, $t4, in_edited
	sw	$t1, in_brush
	j	in_edited

in_start:
	lw	$t0, in_cursor
	lw	$t1, maze_goal
	beq	$t0, $t1, in_nothing
	lw	$s0, maze_start		# old start, redrawn below
	sw	$t0, maze_start
	j	in_endpoint
in_goal:
	lw	$t0, in_cursor
	lw	$t1, maze_start
	beq	$t0, $t1, in_nothing
	lw	$s0, maze_goal
	sw	$t0, maze_goal
in_endpoint:				# the new endpoint must be open
	sll	$t1, $t0, 2
	lw	$t2, terrain($t1)
	bgez	$t2, in_ep_draw
	li	$t2, 1
	sw	$t2, terrain($t1)
in_ep_draw:
	move	$a0, $s0		# redraw the old start / goal
	jal	rend_cell
	li	$s0, ACT_MAZE		# start or goal moved
	j	in_redraw
in_edited:
	li	$s0, ACT_PAINT		# only terrain under the cursor changed
in_redraw:
	lw	$a0, in_cursor
	jal	rend_cell
	jal	in_draw_cursor
	move	$v0, $s0
in_done:
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# in_draw_cursor(): outline the cursor cell if edit mode is on. Leaf
# (tail-jumps into rend_draw_frame).
in_draw_cursor:
	lw	$t0, in_edit
	beqz	$t0, in_dc_off
	lw	$a0, in_cursor
	li	$a1, COL_CURSOR
	j	rend_draw_frame
in_dc_off:
	jr	$ra
