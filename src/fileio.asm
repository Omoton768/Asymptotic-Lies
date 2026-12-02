# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# fileio.asm: file I/O (syscalls 13-16).
# Module rules: prefix every label with fio_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Relative paths resolve from the folder MARS was launched from, not this file's.
# Check for fd < 0. Maze .bin = raw little-endian words. Load/save maze, write results.
#
# .bin layout (MAZE_BYTES = 4104): terrain[0..1023], start, goal, as 32-bit
# little-endian words. That is exactly the in-memory layout of terrain,
# maze_start, maze_goal (the maze .asm declares them back to back), so a save
# is one write and a load is one read plus a copy.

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
fio_status_tab:	.word fio_s_running, fio_s_found, fio_s_nopath
fio_peek:	.space 4
# One game run for fio_append_score, filled in by the game before the call.
# Words rather than arguments so this file never names game.asm's or
# demo.asm's labels: the measurement build includes fileio.asm but not those.
	.align 2
fio_g_maze:	.word 0		# address of the maze's name (asciiz, may end in spaces)
fio_g_walls:	.word 0		# walls the player added
fio_g_work:	.word 0		# this run's work: expanded + 2 per path step
fio_g_score:	.word 0		# its score: work - baseline work (negative if the walls
				# made the search easier); 0x80000001 = blocked, logged empty
fio_g_bexp:	.word 0		# the round's baseline: cells expanded
fio_g_bsteps:	.word 0		#   path steps
fio_g_bwork:	.word 0		#   work
fio_digits:	.space 12
fio_line:	.space 256
	.text

# fio_load_maze(a0 = path) -> v0 = 0 loaded, -1 failed (maze unchanged). Leaf.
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

# fio_save_maze(a0 = path) -> v0 = 0 saved, -1 failed. Leaf.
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

# fio_append_result() -> v0 = 0 ok, -1 failed.
# Appends one CSV line for the current run to results.csv (header first if the
# file is new): algorithm,moves,status,expanded,peak_frontier,path_steps,path_cost
fio_append_result:
	addiu	$sp, $sp, -8
	sw	$ra, 4($sp)
	sw	$s0, 0($sp)
	la	$s0, fio_line		# s0 = write position in the line buffer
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

# fio_append_score() -> v0 = 0 / -1. Appends one line for the run that just
# ended to game_scores.csv (the game logs every scored run, blocked ones too):
#   algorithm,maze,walls_used,status,expanded,path_steps,work,score,
#   baseline_expanded,baseline_steps,baseline_work
# The run's own numbers come from the search's counters (data.asm); the
# game's come from the fio_g_* words above.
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
	lw	$a0, fio_g_maze		# maze name, without its trailing spaces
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

# fio_cat_trim(a0 = string, a1 = dest) -> v0 = dest after the copied text,
# with trailing spaces dropped (layout names are padded for the panel). Leaf.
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

# The helpers below build one line in fio_line. The caller keeps the write
# position in $s0 and they advance it (that's why they may change $s0).

# fio_head(a0 = file name, a1 = header line): if the file is missing or empty,
# put the header at the start of the line being built.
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

# fio_touch(a0 = path): create the file if it's missing (an empty file),
# leave it unchanged if it exists. Leaf.
# Why: MARS 4.5 adds a name to its open-file table BEFORE it tries the open,
# and when a read-only open fails (no such file) it never takes the name out.
# Every later open of that name, for reading or writing, then fails as
# "already open" until the program restarts, so the file could never be
# created. Opening for append (flags 9) creates a missing file instead of
# failing, so the read-only open after a fio_touch can't fail that way.
fio_touch:
	li	$a1, 9			# write, create, append: never truncates
	li	$a2, 0
	li	$v0, 13
	syscall
	bltz	$v0, fio_t_done		# can't create it (no such folder): nothing to do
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

# fio_flush(a0 = file name) -> v0 = 0 / -1: end the line with '\n' and append
# fio_line..s0 to the file (created if needed). Leaf.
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

# fio_comma(): append ',' at s0 (caller's write position). Only for
# fio_append_result, which keeps its position in $s0.
fio_comma:
	li	$t0, 44			# ','
	sb	$t0, 0($s0)
	addiu	$s0, $s0, 1
	jr	$ra

# fio_cat(a0 = string, a1 = dest) -> v0 = dest after the copied text (no NUL). Leaf.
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

# fio_itoa(a0 = value >= 0, a1 = dest) -> v0 = dest after the digits. Leaf.
# Digits come out lowest first, so build them backwards in fio_digits,
# then copy them forwards.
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
