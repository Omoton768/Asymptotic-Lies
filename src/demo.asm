# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# demo.asm: entry point for the animated, interactive build.
#
# Connect Bitmap Display (1x1 units, 512 wide, 512 HIGH, base 0x10010000) and
# the Keyboard and Display MMIO Simulator (only its keyboard box is used: click
# it, then type). Set the Run speed slider to max. Launch MARS from the repo
# root only if you want S / W / the CUSTOM layout to find their files.
#
# Required order in this file (MARS lays memory out in the order it reads it):
#   1. .include "consts.asm", then "build_demo.asm"   emit nothing; must precede every use
#   2. .data, then imageBuffer: .space DISP_BYTES    always the first data
#   3. .include a maze from mazes/, then .include "data.asm"    data only
#   4. .text, .globl main, main:    main's code is the first instruction in .text
#      (MARS starts at the first .text instruction, not at main)
#   5. .include every module after main's code: render, input, stats, fileio,
#      search, queue, stack, heap, deque, dp, mazegen, game
#
# main owns order and state (init, the frame loop, exit). Modules own mechanics.
# Frame loop: handle waiting keys -> if running, step up to k times
#             -> update stats -> wait ~30 ms collecting keys -> repeat
# Every pixel store makes the Bitmap Display repaint, so the side panel's
# stats refresh about 4 times a second while a search runs (every frame when
# idle, which costs nothing when nothing changed).
# The top-left 416x416 of the display is the live grid. The panel (stats.asm)
# is the column on its right (stats, color key, pinned-run caption) and the
# strip below it (controls for the current mode); in the corner they share
# sits a mini map of the run pinned with v, so two algorithms can be compared
# on one maze.
# Keys are listed in input.asm and on screen.

	.include "consts.asm"
	.include "build_demo.asm"

	.data
imageBuffer:	.space DISP_BYTES
	.include "mazes/loops.asm"
	.include "data.asm"
	.include "mazes/bank.asm"	# every layout, for the L key (no files needed)
# ---- demo state (main owns it) ----
demo_running:	.word 0		# 1 = stepping every frame
demo_speed:	.word 2		# steps per frame = 1 << demo_speed (0..8)
demo_layout:	.word 1		# layout shown: 0-6 the bank (starts on LOOPS, the
				# maze included above), 7 CUSTOM (custom.bin), 8 RANDOM
demo_modified:	.word 0		# 1 = edited since it was loaded (shown as '*')
demo_dirty:	.word 0		# 1 = maze painted since the last run_init; init before stepping
demo_gbase:	.word 0		# 1 = a game round's baseline run is playing
demo_frame_n:	.word 0		# frame counter (stats refresh every 8th frame while running)
# compare view: the run pinned to the mini map (key v)
demo_pin_valid:	.word 0		# 1 = the mini map shows a pinned run
demo_pin_algo:	.word 0		# its algorithm id, move set and counters
demo_pin_moves:	.word 0
demo_pin_status: .word 0
demo_pin_exp:	.word 0
demo_pin_peak:	.word 0
demo_pin_steps:	.word 0
demo_pin_cost:	.word 0
demo_mz_custom:	.asciiz "src/mazes/custom.bin"	# S saves here; the CUSTOM layout loads it
demo_n_custom:	.asciiz "CUSTOM  "
demo_n_random:	.asciiz "RANDOM  "
	.align 2
demo_layout_names: .word mzb_n_perfect, mzb_n_loops, mzb_n_empty, mzb_n_open, mzb_n_weighted
		.word mzb_n_zero_one, mzb_n_dp, demo_n_custom, demo_n_random
demo_actions:	.word demo_a_none, demo_a_run, demo_a_step, demo_a_reset, demo_a_algo
		.word demo_a_faster, demo_a_slower, demo_a_moves, demo_a_maze, demo_a_clear
		.word demo_a_scatter, demo_a_randmaze, demo_a_load, demo_a_save, demo_a_result
		.word demo_a_quit, demo_a_edit, demo_a_paint, demo_a_pin, demo_a_game

	.eqv FRAME_MS 30
	.eqv MAX_SPEED 6		# 64 steps per frame, like the reference
	.eqv NLAYOUTS 8		# L cycles 0..7: the 7 bank layouts, then CUSTOM
	.eqv L_CUSTOM 7
	.eqv L_RANDOM 8

	.text
	.globl main
main:
	li	$a0, A_BFS
	jal	algo_select
	jal	run_init
	jal	rend_draw_maze
	jal	rend_panel_fill		# panel background and cell lines (also clears old pixels)
	jal	st_full

demo_frame:
	jal	in_poll			# v0 = key or -1
	bltz	$v0, demo_f_run
	move	$a0, $v0
	jal	in_dispatch		# v0 = action, v1 = argument
	move	$a0, $v1
	sll	$t0, $v0, 2
	lw	$t0, demo_actions($t0)
	jalr	$t0			# carry out the action (a0 = argument)
	j	demo_frame		# handle every waiting key before stepping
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
	jal	demo_finished		# found or no path: stop (and score a game run)
demo_f_stats:
	lw	$t0, demo_running
	beqz	$t0, demo_f_draw	# idle: draw every frame (no change = no output)
	lw	$t1, demo_frame_n	# running: every 8th frame only
	addiu	$t1, $t1, 1
	sw	$t1, demo_frame_n
	andi	$t1, $t1, 7
	bnez	$t1, demo_f_sleep
demo_f_draw:
	jal	st_draw
demo_f_sleep:
	jal	demo_wait		# not SLEEP: see demo_wait
	j	demo_frame

# demo_wait(): let about FRAME_MS milliseconds pass, collecting keys.
# Syscall 32 (the SLEEP macro) would be simpler, but MARS holds its memory
# lock for the whole sleep, and a key typed then can deadlock the keyboard
# tool (see input.asm). This loop reads the clock (syscall 30) instead, so the
# lock is only ever held for one quick instruction, and pumps the keyboard
# every pass so no key sits unread.
demo_wait:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s2, 0($sp)
	li	$v0, 30			# a0 = low 32 bits of the time in ms
	syscall
	move	$s2, $a0
demo_w_loop:
	jal	in_pump
	li	$v0, 30
	syscall
	subu	$t0, $a0, $s2		# ms since we started waiting
	sltiu	$t0, $t0, FRAME_MS
	bnez	$t0, demo_w_loop
	lw	$s2, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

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
	jal	demo_finished		# that step finished the run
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
	li	$t0, 1
	sw	$t0, demo_modified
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
	lw	$t0, gm_on		# game walls are temporary: not an edit
	bnez	$t0, demo_ap_game
	li	$t0, 1
	sw	$t0, demo_modified
demo_ap_game:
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

demo_a_pin:				# copy this run to the mini map (compare view)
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
	jal	st_draw_pin
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_unpin(): if a run is pinned, blank the mini map and forget it.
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
	jal	st_draw_pin
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
demo_up_none:
	jr	$ra

# demo_a_game(): h starts a stump-the-search round, or ends the current one.
# Start: the selected algorithm solves the maze as it is (the baseline),
# animated by the normal frame loop; demo_finished then pins that run to the
# mini map and hands the player GAME_WALLS walls. End: the original maze
# comes back.
demo_a_game:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	lw	$t0, gm_on
	bnez	$t0, demo_g_end
	jal	gm_backup		# remember the maze as it is
	jal	demo_restart
	li	$t0, 1
	sw	$t0, demo_gbase		# this run is the baseline
	sw	$t0, demo_running	# play it in the frame loop
	j	demo_g_done
demo_g_end:
	jal	demo_end_round
demo_g_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_end_round(): put the original maze back and leave game mode.
demo_end_round:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	gm_restore		# original maze back
	sw	$zero, gm_on
	sw	$zero, in_edit
	li	$t0, -2
	sw	$t0, in_brush
	jal	demo_unpin
	jal	demo_restart
	jal	st_draw
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_finished(): a run just ended (found or no path). Stops the frame loop's
# stepping, and in a game either starts the round (if this was the baseline)
# or scores the player's run.
demo_finished:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	sw	$zero, demo_running
	lw	$t0, demo_gbase
	bnez	$t0, demo_fin_base
	lw	$t0, gm_on
	beqz	$t0, demo_fin_done
	jal	gm_finished		# score the player's run
	j	demo_fin_done
demo_fin_base:				# the baseline just finished
	sw	$zero, demo_gbase
	lw	$t0, srch_status
	li	$t1, ST_FOUND
	bne	$t0, $t1, demo_fin_done	# no path even now: nothing to play
	jal	demo_a_pin		# baseline on the mini map
	jal	gm_score		# the baseline is scored like every other run
	move	$a0, $v0
	jal	gm_begin
	li	$t0, 1			# show the cursor, no brush
	sw	$t0, in_edit
	li	$t0, -2
	sw	$t0, in_brush
	jal	demo_restart		# clean left half for the player
	jal	st_draw_game
demo_fin_done:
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
	li	$t0, 1
	sw	$t0, demo_modified
	j	demo_after_change

demo_a_scatter:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	mg_scatter
	li	$t0, 1
	sw	$t0, demo_modified
	j	demo_after_change

demo_a_randmaze:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	mg_maze
	li	$t0, L_RANDOM
	sw	$t0, demo_layout
	sw	$zero, demo_modified
	j	demo_after_change

demo_a_load:				# L: switch to the next layout
	addiu	$sp, $sp, -8		# (in a round: end it, switch, start a new one)
	sw	$ra, 4($sp)
	sw	$s1, 0($sp)
	lw	$s1, gm_on
	beqz	$s1, demo_al_next
	jal	demo_end_round
demo_al_next:
	lw	$t0, demo_layout
	addiu	$t0, $t0, 1
	slti	$t1, $t0, NLAYOUTS
	bnez	$t1, demo_al_set
	li	$t0, 0			# wrap (RANDOM also wraps to the first)
demo_al_set:
	sw	$t0, demo_layout
	li	$t1, L_CUSTOM
	bne	$t0, $t1, demo_al_bank
	la	$a0, demo_mz_custom	# CUSTOM: the file S saved, if MARS can find it
	jal	fio_load_maze
	bgez	$v0, demo_al_loaded
	sw	$zero, demo_layout	# no custom.bin here: go round to the first layout
	li	$t0, 0
demo_al_bank:				# copy bank layout t0 into terrain/start/goal
	sll	$t0, $t0, 2
	lw	$t2, mzb_table($t0)
	la	$t3, terrain
	li	$t4, 1026
demo_al_copy:
	lw	$t5, 0($t2)
	sw	$t5, 0($t3)
	addiu	$t2, $t2, 4
	addiu	$t3, $t3, 4
	addiu	$t4, $t4, -1
	bnez	$t4, demo_al_copy
demo_al_loaded:
	sw	$zero, demo_modified
	jal	demo_unpin
	jal	demo_restart
	beqz	$s1, demo_al_done
	jal	demo_a_game		# a round was on: start a new one here
demo_al_done:
	lw	$s1, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

demo_a_save:
	la	$a0, demo_mz_custom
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
	sw	$zero, demo_gbase	# any restart abandons a baseline in progress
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
