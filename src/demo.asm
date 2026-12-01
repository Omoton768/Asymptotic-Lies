# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# demo.asm: entry point for the animated, interactive build.
#
# Launch MARS from the repo root. Connect Bitmap Display (defaults: 1x1 units,
# 512x256, base 0x10010000). Also connect the Keyboard and Display MMIO
# Simulator (make its window bigger first: the stats panel is ~62 x 12), and
# set the Run speed slider to max.
#
# Required order in this file (MARS lays memory out in the order it reads it):
#   1. .include "consts.asm", then "build_demo.asm"   emit nothing; must precede every use
#   2. .data, then imageBuffer: .space 0x80000    always the first data
#   3. .include a maze from mazes/, then .include "data.asm"    data only
#   4. .text, .globl main, main:    main's code is the first instruction in .text
#      (MARS starts at the first .text instruction, not at main)
#   5. .include every module after main's code: render, input, stats, fileio,
#      search, queue, stack, heap, deque, dp, mazegen, game
#
# main owns order and state (init, the frame loop, exit). Modules own mechanics.
# Frame loop: poll key -> dispatch -> if running, step up to k times
#             -> update stats -> SLEEP -> repeat
# The left 256x256 of the display is the live grid; the right 256x256 shows
# the run pinned with v, so two algorithms can be compared on one maze.
# Keys are listed in input.asm and on screen.

	.include "consts.asm"
	.include "build_demo.asm"

	.data
imageBuffer:	.space 0x80000
	.include "mazes/loops.asm"
	.include "data.asm"
# ---- demo state (main owns it) ----
demo_running:	.word 0		# 1 = stepping every frame
demo_speed:	.word 2		# steps per frame = 1 << demo_speed (0..8)
demo_maze_i:	.word 0		# next entry of demo_mazes for the L key
demo_dirty:	.word 0		# 1 = maze painted since the last run_init; init before stepping
# compare view: the run pinned to the right half (key v)
demo_pin_valid:	.word 0		# 1 = the right half shows a pinned run
demo_pin_algo:	.word 0		# its algorithm id, move set and counters
demo_pin_moves:	.word 0
demo_pin_status: .word 0
demo_pin_exp:	.word 0
demo_pin_peak:	.word 0
demo_pin_steps:	.word 0
demo_pin_cost:	.word 0
demo_mazes:	.word demo_mz0, demo_mz1, demo_mz2, demo_mz3, demo_mz4, demo_mz5, demo_mz6, demo_mz7
demo_mz0:	.asciiz "src/mazes/perfect.bin"
demo_mz1:	.asciiz "src/mazes/loops.bin"
demo_mz2:	.asciiz "src/mazes/empty.bin"
demo_mz3:	.asciiz "src/mazes/open.bin"
demo_mz4:	.asciiz "src/mazes/weighted.bin"
demo_mz5:	.asciiz "src/mazes/zero_one.bin"
demo_mz6:	.asciiz "src/mazes/dp.bin"
demo_mz7:	.asciiz "src/mazes/custom.bin"
	.align 2
demo_actions:	.word demo_a_none, demo_a_run, demo_a_step, demo_a_reset, demo_a_algo
		.word demo_a_faster, demo_a_slower, demo_a_moves, demo_a_maze, demo_a_clear
		.word demo_a_scatter, demo_a_randmaze, demo_a_load, demo_a_save, demo_a_result
		.word demo_a_quit, demo_a_edit, demo_a_paint, demo_a_pin, demo_a_game

	.eqv FRAME_MS 30
	.eqv MAX_SPEED 6		# 64 steps per frame, like the reference
	.eqv NMAZES 8

	.text
	.globl main
main:
	li	$a0, A_BFS
	jal	algo_select
	jal	run_init
	jal	rend_draw_maze
	jal	rend_wipe_right		# clear a pinned run left over from a previous session
	jal	st_full

demo_frame:
	jal	in_poll			# v0 = key or -1
	bltz	$v0, demo_f_run
	move	$s1, $v0
	lw	$t0, st_off		# stats gave up because the MMIO window wasn't
	beqz	$t0, demo_f_key		# connected at startup? A key proves it is now:
	sw	$zero, st_off		# turn the panel back on and draw it in full
	jal	st_full
demo_f_key:
	move	$a0, $s1
	jal	in_dispatch		# v0 = action, v1 = argument
	move	$a0, $v1
	sll	$t0, $v0, 2
	lw	$t0, demo_actions($t0)
	jalr	$t0			# carry out the action (a0 = argument)
demo_f_run:
	lw	$t0, demo_running
	beqz	$t0, demo_f_stats
	lw	$t0, demo_speed
	li	$s0, 1
	sllv	$s0, $s0, $t0		# steps this frame
demo_f_steps:
	lw	$t9, srch_stepfn
	jalr	$t9
	bnez	$v0, demo_f_finished
	addiu	$s0, $s0, -1
	bnez	$s0, demo_f_steps
	j	demo_f_stats
demo_f_finished:
	sw	$zero, demo_running	# found or no path: stop
	lw	$t0, gm_on
	beqz	$t0, demo_f_stats
	jal	gm_finished		# game round: score this run
demo_f_stats:
	jal	st_draw
	SLEEP (FRAME_MS)
	j	demo_frame

# ---- actions: called with a0 = argument; may use $s1 ----

demo_a_none:
	jr	$ra

demo_a_run:				# run / pause (restart first if finished)
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	demo_init_if_dirty
	lw	$t0, srch_status
	beqz	$t0, demo_ar_toggle
	jal	demo_restart
	li	$t0, 1
	sw	$t0, demo_running
	j	demo_ar_done
demo_ar_toggle:
	lw	$t0, demo_running
	xori	$t0, $t0, 1
	sw	$t0, demo_running
demo_ar_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_a_step:				# one step while paused (restart if finished)
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	sw	$zero, demo_running
	jal	demo_init_if_dirty
	lw	$t0, srch_status
	beqz	$t0, demo_as_go
	jal	demo_restart
	j	demo_as_done
demo_as_go:
	lw	$t9, srch_stepfn
	jalr	$t9
	beqz	$v0, demo_as_done	# still running
	lw	$t0, gm_on
	beqz	$t0, demo_as_done
	jal	gm_finished		# that step finished a game run: score it
demo_as_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_a_reset:
	j	demo_restart		# tail call

demo_a_algo:
	sw	$a0, srch_algo
	j	demo_restart

demo_a_faster:
	lw	$t0, demo_speed
	slti	$t1, $t0, MAX_SPEED
	beqz	$t1, demo_af_done
	addiu	$t0, $t0, 1
	sw	$t0, demo_speed
demo_af_done:
	jr	$ra

demo_a_slower:
	lw	$t0, demo_speed
	beqz	$t0, demo_asl_done
	addiu	$t0, $t0, -1
	sw	$t0, demo_speed
demo_asl_done:
	jr	$ra

demo_a_moves:
	lw	$t0, srch_moves
	xori	$t0, $t0, 1
	sw	$t0, srch_moves
	j	demo_restart

demo_a_maze:				# start or goal moved
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s1, 0($sp)
	jal	demo_unpin		# the pinned run was on the old maze
	lw	$s1, srch_expanded	# had the search started?
	sw	$zero, demo_running
	sw	$zero, demo_dirty
	jal	run_init		# new endpoints: start the search over
	beqz	$s1, demo_am_quick
	jal	rend_draw_maze		# old search colors on screen: redraw all
	jal	in_draw_cursor
demo_am_quick:				# else input.asm already redrew the edited cells
	lw	$s1, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

demo_a_paint:				# a wall or cost under the cursor changed
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	demo_unpin
	sw	$zero, demo_running
	lw	$t0, srch_expanded
	beqz	$t0, demo_ap_lazy
	jal	demo_restart		# first edit after a search: clear its colors
	j	demo_ap_done
demo_ap_lazy:				# nothing searched yet: skip the 1024-cell
	li	$t0, 1			# reset on every painted cell and do it once,
	sw	$t0, demo_dirty		# when the next run or step starts
demo_ap_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_a_pin:				# copy this run to the right half (compare view)
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	li	$t0, 1
	sw	$t0, demo_pin_valid
	lw	$t0, srch_algo
	sw	$t0, demo_pin_algo
	lw	$t1, srch_moves
	li	$t2, A_DP
	bne	$t0, $t2, demo_pn_moves
	li	$t1, 1			# DP always moves right/down
demo_pn_moves:
	sw	$t1, demo_pin_moves
	lw	$t0, srch_status
	sw	$t0, demo_pin_status
	lw	$t0, srch_expanded
	sw	$t0, demo_pin_exp
	lw	$t0, srch_frmax
	sw	$t0, demo_pin_peak
	lw	$t0, path_len
	sw	$t0, demo_pin_steps
	lw	$t0, path_cost
	sw	$t0, demo_pin_cost
	jal	rend_draw_pinned
	jal	st_full
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_unpin(): if a run is pinned, blank the right half and forget it.
# During a game round the pin is the baseline, so it stays.
demo_unpin:
	lw	$t0, gm_on
	bnez	$t0, demo_up_none
	lw	$t0, demo_pin_valid
	beqz	$t0, demo_up_none
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	sw	$zero, demo_pin_valid
	jal	rend_clear_pinned
	jal	st_full
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
demo_up_none:
	jr	$ra

# demo_a_game(): h starts a stump-the-search round, or ends the current one.
# Start: the selected algorithm solves the maze as it is (the baseline), that
# run is pinned to the right half, then the player gets GAME_WALLS walls.
# End: the original maze comes back.
demo_a_game:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	lw	$t0, gm_on
	bnez	$t0, demo_g_end
	jal	gm_backup		# remember the maze as it is
	jal	demo_restart
demo_g_base:				# baseline: solve it before the player touches it
	lw	$t9, srch_stepfn
	jalr	$t9
	beqz	$v0, demo_g_base
	li	$t0, ST_FOUND
	bne	$v0, $t0, demo_g_done	# no path even now: nothing to play
	jal	demo_a_pin		# baseline on the right half
	lw	$a0, srch_expanded
	jal	gm_begin
	li	$t0, 1			# show the cursor, no brush
	sw	$t0, in_edit
	li	$t0, -2
	sw	$t0, in_brush
	jal	demo_restart		# clean left half for the player
	jal	st_full
	j	demo_g_done
demo_g_end:
	jal	gm_restore		# original maze back
	sw	$zero, gm_on
	sw	$zero, in_edit
	li	$t0, -2
	sw	$t0, in_brush
	jal	demo_unpin
	jal	demo_restart
	jal	st_full
demo_g_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_init_if_dirty(): after painting, start the search over before it runs.
demo_init_if_dirty:
	lw	$t0, demo_dirty
	beqz	$t0, demo_id_clean
	sw	$zero, demo_dirty
	j	run_init		# tail call
demo_id_clean:
	jr	$ra

demo_a_clear:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	mg_clear
	j	demo_after_change

demo_a_scatter:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	mg_scatter
	j	demo_after_change

demo_a_randmaze:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	mg_maze
	j	demo_after_change

demo_a_load:				# load the next maze file that opens
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s1, 0($sp)
	jal	demo_unpin
	li	$s1, NMAZES		# tries
demo_al_try:
	lw	$t0, demo_maze_i
	sll	$t1, $t0, 2
	lw	$a0, demo_mazes($t1)
	addiu	$t0, $t0, 1
	slti	$t1, $t0, NMAZES
	bnez	$t1, demo_al_keep
	li	$t0, 0
demo_al_keep:
	sw	$t0, demo_maze_i
	jal	fio_load_maze
	bgez	$v0, demo_al_ok
	addiu	$s1, $s1, -1
	bnez	$s1, demo_al_try
demo_al_ok:
	jal	demo_restart
	lw	$s1, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

demo_a_save:
	la	$a0, demo_mz7
	j	fio_save_maze		# tail call

demo_a_result:
	j	fio_append_result	# tail call

demo_a_quit:
	li	$v0, 10
	syscall

demo_a_edit:				# edit mode on/off: stop running
	sw	$zero, demo_running
	jr	$ra

# demo_after_change: shared tail of the maze-changing actions. Expects the
# caller's $ra saved at 0($sp) (4 bytes).
demo_after_change:
	jal	demo_unpin		# the pinned run was on the old maze
	jal	demo_restart
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_restart(): stop, start the selected algorithm over, redraw everything.
demo_restart:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	sw	$zero, demo_running
	sw	$zero, demo_dirty
	jal	run_init
	jal	rend_draw_maze
	jal	in_draw_cursor
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

	.include "render.asm"
	.include "input.asm"
	.include "stats.asm"
	.include "fileio.asm"
	.include "search.asm"
	.include "queue.asm"
	.include "stack.asm"
	.include "heap.asm"
	.include "deque.asm"
	.include "dp.asm"
	.include "mazegen.asm"
	.include "game.asm"
