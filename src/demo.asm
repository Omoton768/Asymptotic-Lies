# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# demo.asm: entry point for the interactive build, the stump-the-search game
# (rules in game.asm).
#
# Bitmap Display: unit 1x1, 512x512, base 0x10010000; set the size before you
# connect it, or the bottom half stays black. Connect the Keyboard and Display
# MMIO Simulator too (type in its lower box) and set the Run speed slider to max.

	.include "consts.asm"
	.include "build_demo.asm"

# Same data order as measure_main.asm, so addresses match.
	.data
imageBuffer:	.space DISP_BYTES	# first data: the display reads 0x10010000
	.include "mazes/loops.asm"
	.include "data.asm"
	.include "mazes/bank.asm"	# every layout, for the L key
# ---- demo state (stats, game, input and the harness read it) ----
demo_running:	.word 0		# 1 = stepping every frame
demo_speed:	.word 2		# steps per frame = 1 << demo_speed (0..MAX_SPEED)
demo_layout:	.word 1		# 0-6 = bank layout, 7 = RANDOM; starts on LOOPS
demo_dirty:	.word 0		# 1 = walls changed since run_init
demo_gbase:	.word 0		# 1 = the baseline run is playing
demo_frame_n:	.word 0
demo_elapsed:	.word 0		# ms this run spent running, pauses excluded
demo_last_ms:	.word 0		# syscall 30 time at the last frame's start
# the pinned run (the round's baseline)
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
# in ACT_* order (consts.asm)
demo_actions:	.word demo_a_none, demo_a_run, demo_a_step, demo_a_reset, demo_a_algo
		.word demo_a_faster, demo_a_slower, demo_a_wall, demo_a_nextmaze
		.word demo_a_randmaze, demo_a_clearwalls, demo_a_quit

	.eqv FRAME_MS 30
	.eqv MAX_SPEED 6		# 1 << 6 = 64 steps per frame
	.eqv NLAYOUTS 7		# layouts the L key cycles through
	.eqv L_RANDOM 7

# MARS starts at the first .text instruction, not at main, so keep main first.
	.text
	.globl main
main:
	la	$t0, in_pump		# pump keys during full redraws
	sw	$t0, rend_tick
	li	$a0, A_ASTAR		# A* is the most fun to stump
	jal	algo_select
	jal	run_init
	jal	srch_graph
	jal	rend_panel_fill		# also clears old pixels
	jal	st_full
	jal	demo_new_round

# Frame loop: keys, steps, stats, then a FRAME_MS wait.
demo_frame:
	li	$v0, 30			# time the run (demo_elapsed)
	syscall
	lw	$t0, demo_last_ms
	sw	$a0, demo_last_ms
	lw	$t1, demo_running
	beqz	$t1, demo_f_keys
	subu	$t0, $a0, $t0
	sltiu	$t1, $t0, 1000		# skip gaps of 1 s or more (e.g. the slider)
	beqz	$t1, demo_f_keys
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
	jalr	$t0
	j	demo_frame		# handle every waiting key before stepping
demo_f_run:
	lw	$t0, demo_running
	beqz	$t0, demo_f_stats
	lw	$t0, demo_speed
	li	$s0, 1
	sllv	$s0, $s0, $t0		# s0 = steps this frame
	lw	$t0, demo_gbase		# the baseline always plays at top speed
	beqz	$t0, demo_f_steps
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
	jal	demo_finished
demo_f_stats:
	lw	$t0, demo_running
	beqz	$t0, demo_f_draw	# idle: every frame
	lw	$t1, demo_frame_n	# running: every 8th (each pixel store repaints)
	addiu	$t1, $t1, 1
	sw	$t1, demo_frame_n
	andi	$t1, $t1, 7
	bnez	$t1, demo_f_sleep
demo_f_draw:
	jal	st_draw
demo_f_sleep:
	jal	demo_wait		# not SLEEP: see demo_wait
	j	demo_frame

# demo_wait(): pump keys for about FRAME_MS ms, returning early once one is
# waiting. Not syscall 32: MARS holds its memory lock while sleeping, which
# can deadlock the keyboard tool (see input.asm).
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
	subu	$t0, $a0, $s2
	sltiu	$t0, $t0, FRAME_MS
	bnez	$t0, demo_w_loop
demo_w_done:
	lw	$s2, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# ---- actions: a0 = argument; may use $s1 ----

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
	jal	demo_finished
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
demo_aw_lazy:				# nothing searched yet: defer run_init
	li	$t0, 1
	sw	$t0, demo_dirty
demo_aw_done:
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

demo_pin:				# pin this run to the mini map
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

# demo_unpin(): blank the mini map and forget its run, unless a round is on.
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

# demo_new_round(): start the baseline run on the maze as it is; demo_finished
# then starts the round. Call demo_end_round first if a round is on.
demo_new_round:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	jal	gm_prepare
	jal	demo_unpin
	jal	gm_backup
	jal	demo_restart
	li	$t0, 1
	sw	$t0, demo_gbase
	sw	$t0, demo_running
	jal	st_draw			# show ROUND: BASELINE right away
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# demo_end_round(): if a round is on, end it and restore the maze from before
# the player's walls. Leaf, since it tail-calls gm_restore (also a leaf).
demo_end_round:
	lw	$t0, gm_on
	beqz	$t0, demo_er_done
	sw	$zero, gm_on
	j	gm_restore
demo_er_done:
	jr	$ra

# demo_finished(): a run just ended. Stop stepping, then start the round if it
# was the baseline, or score it if a round is on.
demo_finished:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	sw	$zero, demo_running
	lw	$t0, demo_gbase
	bnez	$t0, demo_fin_base
	lw	$t0, gm_on
	beqz	$t0, demo_fin_done
	jal	gm_finished
	j	demo_fin_done
demo_fin_base:
	sw	$zero, demo_gbase
	lw	$t0, srch_status
	li	$t1, ST_FOUND
	bne	$t0, $t1, demo_fin_nopath	# no path even now: nothing to play
	jal	demo_pin
	jal	gm_work		# v0 = the work every run is scored against
	move	$a0, $v0
	jal	gm_begin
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

# demo_init_if_dirty(): if walls changed since run_init, start the search over.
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
	jal	demo_end_round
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
	sw	$zero, gm_nopath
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
