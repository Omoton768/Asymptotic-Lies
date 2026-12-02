# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# demo.asm: entry point for the animated, interactive build: the
# stump-the-search game (rules in game.asm). It opens straight into a round.
#
# Connect Bitmap Display (1x1 units, 512 wide, 512 HIGH, base 0x10010000) and
# the Keyboard and Display MMIO Simulator (only its keyboard box is used: click
# it, then type). Set the Run speed slider to max.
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
# A round: the selected algorithm first solves the maze as it is (the
# baseline, played at top speed), which is pinned to the mini map; then the
# player adds walls (input.asm) and runs the search again to score.
# The top-left 352x352 of the display is the live grid. The panel (stats.asm)
# is the column on its right (the algorithm and its complexity with a live
# work bound, the live run, the game, the color key, and a mini map of the
# round's baseline run) and the strip below the grid (the rules and controls).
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
				# maze included above), 7 RANDOM
demo_dirty:	.word 0		# 1 = wall added since the last run_init; init before stepping
demo_gbase:	.word 0		# 1 = a game round's baseline run is playing
demo_frame_n:	.word 0		# frame counter (stats refresh every 8th frame while running)
demo_elapsed:	.word 0		# ms this run has spent running (paused time not counted)
demo_last_ms:	.word 0		# clock (syscall 30) at the start of the last frame
# the round's baseline run, pinned to the mini map
demo_pin_valid:	.word 0		# 1 = the mini map shows a pinned run
demo_pin_algo:	.word 0		# its algorithm id, move set and counters
demo_pin_moves:	.word 0
demo_pin_status: .word 0
demo_pin_exp:	.word 0
demo_pin_peak:	.word 0
demo_pin_steps:	.word 0
demo_pin_cost:	.word 0
demo_n_random:	.asciiz "RANDOM  "
	.align 2
demo_layout_names: .word mzb_n_perfect, mzb_n_loops, mzb_n_empty, mzb_n_open, mzb_n_weighted
		.word mzb_n_zero_one, mzb_n_dp, demo_n_random
demo_actions:	.word demo_a_none, demo_a_run, demo_a_step, demo_a_reset, demo_a_algo
		.word demo_a_faster, demo_a_slower, demo_a_wall, demo_a_nextmaze
		.word demo_a_randmaze, demo_a_clearwalls, demo_a_quit

	.eqv FRAME_MS 30
	.eqv MAX_SPEED 6		# 64 steps per frame, like the reference
	.eqv NLAYOUTS 7		# l cycles through the 7 bank layouts
	.eqv L_RANDOM 7

	.text
	.globl main
main:
	la	$t0, in_pump		# full redraws collect keys as they go, so
	sw	$t0, rend_tick		# keys typed meanwhile aren't lost
	li	$a0, A_ASTAR		# A* is the most fun to stump
	jal	algo_select
	jal	run_init
	jal	srch_graph
	jal	rend_panel_fill		# panel background and cell lines (also clears old pixels)
	jal	st_full
	jal	demo_new_round		# the program is the game: start a round

demo_frame:
	li	$v0, 30			# time the run: add this frame's ms while running
	syscall
	lw	$t0, demo_last_ms
	sw	$a0, demo_last_ms
	lw	$t1, demo_running
	beqz	$t1, demo_f_keys
	subu	$t0, $a0, $t0		# ms since the last frame started
	sltiu	$t1, $t0, 1000		# (a pause of a second or more, e.g. the
	beqz	$t1, demo_f_keys	# Run speed slider, doesn't count)
	lw	$t1, demo_elapsed
	addu	$t1, $t1, $t0
	sw	$t1, demo_elapsed
demo_f_keys:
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
	lw	$t0, demo_gbase		# a game's baseline plays at top speed, so
	beqz	$t0, demo_f_steps	# the round starts about a second after h
	li	$s0, 64
demo_f_steps:
	lw	$t9, srch_stepfn
	jalr	$t9
	bnez	$v0, demo_f_finished
	jal	in_pump			# keys typed during a long frame aren't lost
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

# demo_wait(): let about FRAME_MS milliseconds pass, collecting keys, but stop
# as soon as a key is waiting so it's handled right away (moves feel instant).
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
	lw	$t0, in_kq_head		# a key is waiting: handle it now
	lw	$t1, in_kq_tail
	bne	$t0, $t1, demo_w_done
	li	$v0, 30
	syscall
	subu	$t0, $a0, $s2		# ms since we started waiting
	sltiu	$t0, $t0, FRAME_MS
	bnez	$t0, demo_w_loop
demo_w_done:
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

demo_a_algo:				# 1-7: new round with that algorithm
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s1, 0($sp)
	move	$s1, $a0
	jal	demo_end_round
	sw	$s1, srch_algo
	jal	demo_new_round
	lw	$s1, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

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

demo_a_wall:				# the player added or took back a wall
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	sw	$zero, demo_running
	lw	$t0, srch_expanded
	beqz	$t0, demo_aw_lazy
	jal	demo_restart		# first wall after a run: clear its colors
	j	demo_aw_done
demo_aw_lazy:				# nothing searched yet: skip the 1024-cell
	li	$t0, 1			# reset on every wall and do it once, when
	sw	$t0, demo_dirty		# the next run or step starts
demo_aw_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_pin:				# copy this run to the mini map (the baseline)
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
# During a round the pin is its baseline, so it stays.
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

# demo_new_round(): start a round on the maze as it is now. The selected
# algorithm first solves it (the baseline, played at top speed by the frame
# loop, with other keys ignored); demo_finished then pins that run to the mini
# map and hands the player GAME_WALLS walls. Call demo_end_round first if a
# round is on.
demo_new_round:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	gm_prepare		# clear the last round's numbers
	jal	demo_unpin		# and its baseline
	jal	gm_backup		# remember the maze as it is
	jal	demo_restart
	li	$t0, 1
	sw	$t0, demo_gbase		# this run is the baseline
	sw	$t0, demo_running	# play it in the frame loop
	jal	st_draw			# show ROUND: BASELINE and a full set of walls now
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_end_round(): if a round is on, end it and put the maze back as it was
# before the player's walls. Leaf (tail-calls gm_restore, which is a leaf).
demo_end_round:
	lw	$t0, gm_on
	beqz	$t0, demo_er_done
	sw	$zero, gm_on
	j	gm_restore
demo_er_done:
	jr	$ra

# demo_finished(): a run just ended (found or no path). Stops the frame loop's
# stepping, and either starts the round (if this was the baseline) or scores
# the player's run.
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
	bne	$t0, $t1, demo_fin_nopath	# no path even now: nothing to play
	jal	demo_pin		# baseline on the mini map
	jal	gm_work		# the baseline's work: what every run is scored against
	move	$a0, $v0
	jal	gm_begin		# round on: the cursor shows from here
	jal	demo_restart		# clean grid for the player
	jal	st_draw_game
	j	demo_fin_done
demo_fin_nopath:			# say why no round started (stats.asm)
	li	$t0, 1
	sw	$t0, gm_nopath
	jal	st_draw
demo_fin_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_init_if_dirty(): after painting, start the search over before it runs.
demo_init_if_dirty:
	lw	$t0, demo_dirty
	beqz	$t0, demo_id_clean
	sw	$zero, demo_dirty
	sw	$zero, demo_elapsed
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	run_init
	jal	srch_graph		# the player's walls changed V and E
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
demo_id_clean:
	jr	$ra

demo_a_clearwalls:			# c: new round on the same maze, walls gone
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	demo_end_round		# puts the maze back as it was
	jal	demo_new_round
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_a_randmaze:			# m: new round on a random perfect maze
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	demo_end_round
	jal	mg_maze
	li	$t0, L_RANDOM
	sw	$t0, demo_layout
	jal	demo_new_round
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_a_nextmaze:			# l: new round on the next built-in layout
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	demo_end_round
	lw	$t0, demo_layout
	addiu	$t0, $t0, 1
	slti	$t1, $t0, NLAYOUTS
	bnez	$t1, demo_nm_set
	li	$t0, 0			# wrap (RANDOM also goes back to the first)
demo_nm_set:
	sw	$t0, demo_layout
	sll	$t0, $t0, 2		# copy bank layout t0 into terrain/start/goal
	lw	$t2, mzb_table($t0)
	la	$t3, terrain
	li	$t4, 1026
demo_nm_copy:
	lw	$t5, 0($t2)
	sw	$t5, 0($t3)
	addiu	$t2, $t2, 4
	addiu	$t3, $t3, 4
	addiu	$t4, $t4, -1
	bnez	$t4, demo_nm_copy
	jal	demo_new_round
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_a_quit:
	li	$v0, 10
	syscall

# demo_restart(): stop, start the selected algorithm over, redraw everything.
demo_restart:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	sw	$zero, demo_running
	sw	$zero, demo_dirty
	sw	$zero, demo_gbase	# any restart abandons a baseline in progress
	sw	$zero, gm_nopath	# and clears the "no path to play" note
	sw	$zero, demo_elapsed
	jal	run_init
	jal	srch_graph		# V, E, H, R for the panel's work bound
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
