# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# fileio.asm: maze .bin load and save, plus the CSV logs (syscalls 13-16).
# Relative paths resolve from the folder MARS was launched from, not this file's.
#
# A .bin is MAZE_BYTES of little-endian words: terrain[0..1023], start, goal.
# The maze .asm declares them back to back in that order, so a save is one write.

# Private data only. The section must end in .text, or the code after this
# file's .include lands in the data segment with no error.
	.data
fio_csv_name:	.asciiz "results.csv"
fio_csv_head:	.asciiz "algorithm,moves,status,expanded,peak_frontier,path_steps,path_cost\n"
fio_score_name:	.asciiz "game_scores.csv"
fio_score_head:	.asciiz "algorithm,maze,walls_used,status,expanded,path_steps,work,score,baseline_expanded,baseline_steps,baseline_work\n"
fio_s_4way:	.asciiz "4way"
fio_s_rd:	.asciiz "rightdown"
fio_s_running:	.asciiz "running"
fio_s_found:	.asciiz "found"
fio_s_nopath:	.asciiz "nopath"
	.align 2
fio_status_tab:	.word fio_s_running, fio_s_found, fio_s_nopath	# indexed by ST_* value
fio_peek:	.space 4
# Set by the game before it calls fio_append_score. They're declared here so
# this file names no game or demo label: the measurement build has neither.
	.align 2
fio_g_maze:	.word 0		# address of the maze's name (asciiz, may end in spaces)
fio_g_walls:	.word 0		# walls the player added
fio_g_work:	.word 0		# this run's work
fio_g_score:	.word 0		# work - baseline work (may be negative), or GM_BLOCKED
fio_g_bexp:	.word 0		# the round's baseline: cells expanded
fio_g_bsteps:	.word 0		#   path steps
fio_g_bwork:	.word 0		#   work
fio_digits:	.space 12
fio_line:	.space 256
	.text

# fio_load_maze(a0 = path): v0 = 0 loaded, or -1 failed (maze unchanged). Leaf.
# Reads into fr_buf first so a short or bad file can't half-overwrite the maze.
fio_load_maze:
	li	$a1, 0			# flags 0: read only
	li	$a2, 0
	li	$v0, 13
	syscall
	bltz	$v0, fio_fail		# fd < 0: no such file
	move	$t0, $v0
	move	$a0, $t0
	la	$a1, fr_buf
	li	$a2, 4108		# one word more than a maze, so a longer file is caught
	li	$v0, 14
	syscall
	move	$t1, $v0		# bytes read
	move	$a0, $t0
	li	$v0, 16
	syscall
	li	$t2, MAZE_BYTES
	bne	$t1, $t2, fio_fail
	la	$t3, fr_buf
	lw	$t4, 4096($t3)		# start must be a cell number
	sltiu	$t5, $t4, NCELLS
	beqz	$t5, fio_fail
	lw	$t4, 4100($t3)		# goal too
	sltiu	$t5, $t4, NCELLS
	beqz	$t5, fio_fail
	la	$t4, terrain
	li	$t5, 1026
fio_copy:
	lw	$t6, 0($t3)
	sw	$t6, 0($t4)
	addiu	$t3, $t3, 4
	addiu	$t4, $t4, 4
	addiu	$t5, $t5, -1
	bnez	$t5, fio_copy
	li	$v0, 0
	jr	$ra
fio_fail:
	li	$v0, -1
	jr	$ra

# fio_save_maze(a0 = path): v0 = 0 saved, or -1 failed. Leaf.
fio_save_maze:
	li	$a1, 1			# flags 1: write, create / truncate
	li	$a2, 0
	li	$v0, 13
	syscall
	bltz	$v0, fio_fail
	move	$t0, $v0
	move	$a0, $t0
	la	$a1, terrain
	li	$a2, MAZE_BYTES
	li	$v0, 15
	syscall
	move	$t1, $v0
	move	$a0, $t0
	li	$v0, 16
	syscall
	li	$t2, MAZE_BYTES
	bne	$t1, $t2, fio_fail
	li	$v0, 0
	jr	$ra

# fio_append_result(): append the current run to results.csv (header first if
# the file is new). v0 = 0 ok, or -1 failed.
fio_append_result:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	la	$s0, fio_line		# s0 = write position
	la	$a0, fio_csv_name
	la	$a1, fio_csv_head
	jal	fio_head
	jal	srch_desc
	lw	$a0, D_ARG($v0)
	move	$a1, $s0
	jal	fio_cat
	move	$s0, $v0
	jal	fio_comma
	la	$a0, fio_s_rd		# DP always moves right/down
	lw	$t0, srch_algo
	li	$t1, A_DP
	beq	$t0, $t1, fio_ar_moves
	la	$a0, fio_s_4way
	lw	$t0, srch_moves
	beqz	$t0, fio_ar_moves
	la	$a0, fio_s_rd
fio_ar_moves:
	move	$a1, $s0
	jal	fio_cat
	move	$s0, $v0
	jal	fio_comma
	lw	$t0, srch_status
	sll	$t0, $t0, 2
	lw	$a0, fio_status_tab($t0)
	move	$a1, $s0
	jal	fio_cat
	move	$s0, $v0
	jal	fio_comma
	lw	$a0, srch_expanded
	jal	fio_num
	jal	fio_comma
	lw	$a0, srch_frmax
	jal	fio_num
	jal	fio_comma
	lw	$a0, path_len
	jal	fio_num
	jal	fio_comma
	lw	$a0, path_cost
	jal	fio_num
	la	$a0, fio_csv_name
	jal	fio_flush
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# fio_append_score(): append the run that just ended to game_scores.csv, from
# the search's counters and the fio_g_* words. v0 = 0 ok, or -1 failed.
fio_append_score:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	la	$s0, fio_line
	la	$a0, fio_score_name
	la	$a1, fio_score_head
	jal	fio_head
	jal	srch_desc
	lw	$a0, D_ARG($v0)
	move	$a1, $s0
	jal	fio_cat
	move	$s0, $v0
	jal	fio_comma
	lw	$a0, fio_g_maze
	move	$a1, $s0
	jal	fio_cat_trim
	move	$s0, $v0
	jal	fio_comma
	lw	$a0, fio_g_walls
	jal	fio_num
	jal	fio_comma
	lw	$t0, srch_status
	sll	$t0, $t0, 2
	lw	$a0, fio_status_tab($t0)
	move	$a1, $s0
	jal	fio_cat
	move	$s0, $v0
	jal	fio_comma
	lw	$a0, srch_expanded
	jal	fio_num
	jal	fio_comma
	lw	$a0, path_len
	jal	fio_num
	jal	fio_comma
	lw	$a0, fio_g_work
	jal	fio_num
	jal	fio_comma
	lw	$a0, fio_g_score
	li	$t0, GM_BLOCKED
	beq	$a0, $t0, fio_as_noscore	# blocked: leave the score empty
	jal	fio_num
fio_as_noscore:
	jal	fio_comma
	lw	$a0, fio_g_bexp
	jal	fio_num
	jal	fio_comma
	lw	$a0, fio_g_bsteps
	jal	fio_num
	jal	fio_comma
	lw	$a0, fio_g_bwork
	jal	fio_num
	la	$a0, fio_score_name
	jal	fio_flush
	lw	$s0, 0($sp)
	lw	$ra, 4($sp)
	addiu	$sp, $sp, 8
	jr	$ra

# fio_cat_trim(a0 = string, a1 = dest): fio_cat, minus trailing spaces (layout
# names are padded for the panel). v0 = dest just past the last non-space. Leaf.
fio_cat_trim:
	move	$v0, $a1		# v0 = just past the last non-space copied
fio_ct_loop:
	lbu	$t0, 0($a0)
	beqz	$t0, fio_ct_end
	sb	$t0, 0($a1)
	addiu	$a0, $a0, 1
	addiu	$a1, $a1, 1
	li	$t1, 32
	beq	$t0, $t1, fio_ct_loop
	move	$v0, $a1
	j	fio_ct_loop
fio_ct_end:
	jr	$ra

# fio_head, fio_num, fio_comma and fio_flush write at $s0, the caller's
# position in fio_line, and advance it.

# fio_head(a0 = file name, a1 = header line): if the file is missing or empty,
# put the header at s0.
fio_head:
	addiu	$sp, $sp, -12
	sw	$ra, 8($sp)
	sw	$a1, 4($sp)
	sw	$a0, 0($sp)
	jal	fio_touch		# make sure it exists before the read-only open
	lw	$a0, 0($sp)
	li	$a1, 0			# try to read one byte
	li	$a2, 0
	li	$v0, 13
	syscall
	bltz	$v0, fio_h_add		# no such file yet
	move	$t0, $v0
	move	$a0, $t0
	la	$a1, fio_peek
	li	$a2, 1
	li	$v0, 14
	syscall
	move	$t1, $v0
	move	$a0, $t0
	li	$v0, 16
	syscall
	bgtz	$t1, fio_h_done		# file has data: no header
fio_h_add:
	lw	$a0, 4($sp)
	move	$a1, $s0
	jal	fio_cat
	move	$s0, $v0
fio_h_done:
	lw	$ra, 8($sp)
	addiu	$sp, $sp, 12
	jr	$ra

# fio_touch(a0 = path): create the file, empty, if it's missing. Leaf.
# MARS 4.5 bug: once a read-only open fails, every later open of that name
# fails until the program restarts. An append open (flags 9) creates the file.
fio_touch:
	li	$a1, 9			# write, create, append: never truncates
	li	$a2, 0
	li	$v0, 13
	syscall
	bltz	$v0, fio_t_done		# no such folder: nothing to do
	move	$a0, $v0
	li	$v0, 16
	syscall
fio_t_done:
	jr	$ra

# fio_num(a0 = value, may be negative): append it at s0.
fio_num:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	bgez	$a0, fio_n_pos		# negative (a score): '-' then the magnitude
	li	$t0, 45
	sb	$t0, 0($s0)
	addiu	$s0, $s0, 1
	subu	$a0, $zero, $a0
fio_n_pos:
	move	$a1, $s0
	jal	fio_itoa
	move	$s0, $v0
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# fio_flush(a0 = file name): end the line with '\n' and append fio_line up to
# s0 to the file, creating it if needed. v0 = 0 ok, or -1 failed. Leaf.
fio_flush:
	li	$t0, 10			# '\n'
	sb	$t0, 0($s0)
	addiu	$s0, $s0, 1
	li	$a1, 9			# flags 9: write, create, append
	li	$a2, 0
	li	$v0, 13
	syscall
	bltz	$v0, fio_fl_fail
	move	$t0, $v0
	move	$a0, $t0
	la	$a1, fio_line
	subu	$a2, $s0, $a1		# line length
	li	$v0, 15
	syscall
	move	$a0, $t0
	li	$v0, 16
	syscall
	li	$v0, 0
	jr	$ra
fio_fl_fail:
	li	$v0, -1
	jr	$ra

# fio_comma(): append ',' at s0. Leaf.
fio_comma:
	li	$t0, 44			# ','
	sb	$t0, 0($s0)
	addiu	$s0, $s0, 1
	jr	$ra

# fio_cat(a0 = string, a1 = dest): copy it without the NUL. v0 = dest just
# past the copy. Leaf.
fio_cat:
	lbu	$t0, 0($a0)
	beqz	$t0, fio_cat_end
	sb	$t0, 0($a1)
	addiu	$a0, $a0, 1
	addiu	$a1, $a1, 1
	j	fio_cat
fio_cat_end:
	move	$v0, $a1
	jr	$ra

# fio_itoa(a0 = value >= 0, a1 = dest): write it in decimal; v0 = dest past
# the digits. Leaf. Digits are built backwards in fio_digits, then copied.
fio_itoa:
	la	$t0, fio_digits
	addiu	$t0, $t0, 11		# t0 = last byte of the scratch area
	move	$t1, $t0
	li	$t2, 10
fio_it_digit:
	divu	$a0, $t2
	mfhi	$t3			# remainder = lowest digit
	mflo	$a0
	addiu	$t3, $t3, 48		# '0'
	sb	$t3, 0($t1)
	addiu	$t1, $t1, -1
	bnez	$a0, fio_it_digit
fio_it_copy:
	addiu	$t1, $t1, 1
	lbu	$t3, 0($t1)
	sb	$t3, 0($a1)
	addiu	$a1, $a1, 1
	bne	$t1, $t0, fio_it_copy
	move	$v0, $a1
	jr	$ra
