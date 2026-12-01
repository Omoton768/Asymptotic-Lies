# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# mazegen.asm: change the maze in place (demo keys c, g, m). Demo build only.
# Module rules: prefix every label with mg_ (all included files share one
# label namespace). Private data only; anything the search touches goes in
# data.asm. If this file has a .data section, it must END in .text, or the code
# after its .include lands in the data segment with no error.
#
# Random numbers: syscall 42 (a0 = generator 0, a1 = bound) -> a0 in [0, bound).
# The outer ring always stays wall (search_init enforces it anyway).

	.data
	.align 2			# .space doesn't align itself, and we store words here
mg_cand:	.space 16		# up to 4 candidate directions
	.text

# mg_clear(): every inner cell open with cost 1. Leaf.
mg_clear:
	la	$t0, terrain
	li	$t1, 0			# cell
	li	$t2, 1
mg_c_loop:
	sra	$t3, $t1, 5		# inner cell? row and col both in 1..30
	addiu	$t3, $t3, -1
	sltiu	$t3, $t3, 30
	beqz	$t3, mg_c_next
	andi	$t3, $t1, 31
	addiu	$t3, $t3, -1
	sltiu	$t3, $t3, 30
	beqz	$t3, mg_c_next
	sw	$t2, 0($t0)
mg_c_next:
	addiu	$t0, $t0, 4
	addiu	$t1, $t1, 1
	slti	$t3, $t1, NCELLS
	bnez	$t3, mg_c_loop
	jr	$ra

# mg_scatter(): give about 30% of open cells a random cost 2..9 (start and
# goal excepted), like the reference's "G" key. Leaf.
mg_scatter:
	la	$t0, terrain
	li	$t1, 0
mg_s_loop:
	lw	$t2, 0($t0)
	bltz	$t2, mg_s_next		# wall
	lw	$t3, maze_start
	beq	$t1, $t3, mg_s_next
	lw	$t3, maze_goal
	beq	$t1, $t3, mg_s_next
	li	$v0, 42
	li	$a0, 0
	li	$a1, 10
	syscall				# a0 = 0..9
	slti	$t3, $a0, 3		# 3 in 10
	beqz	$t3, mg_s_next
	li	$v0, 42
	li	$a0, 0
	li	$a1, 8
	syscall
	addiu	$a0, $a0, 2		# 2..9
	sw	$a0, 0($t0)
mg_s_next:
	addiu	$t0, $t0, 4
	addiu	$t1, $t1, 1
	slti	$t3, $t1, NCELLS
	bnez	$t3, mg_s_loop
	jr	$ra

# mg_maze(): random perfect maze (randomized depth-first "recursive
# backtracker", the same idea as the reference's generate_maze). Rooms are the
# cells at odd row and odd column 1..29; carving a passage opens a room and the
# wall cell between it and the previous room. fr_buf is the explicit stack.
# Start goes to (1,1), goal to (29,29). Calls mg_try, so it saves $ra.
mg_maze:
	addiu	$sp, $sp, -4
	sw	$ra, 0($sp)
	la	$t0, terrain		# everything wall
	li	$t1, NCELLS
	li	$t2, WALL
mg_m_fill:
	sw	$t2, 0($t0)
	addiu	$t0, $t0, 4
	addiu	$t1, $t1, -1
	bnez	$t1, mg_m_fill
	li	$t0, 33			# room (1,1) is open and on the stack
	li	$t1, 132		# 33 * 4
	li	$t2, 1
	sw	$t2, terrain($t1)
	la	$t9, fr_buf
	sw	$t0, 0($t9)
	li	$t8, 1			# stack size
mg_m_loop:
	beqz	$t8, mg_m_done
	addiu	$t1, $t8, -1
	sll	$t1, $t1, 2
	addu	$t1, $t1, $t9
	lw	$t0, 0($t1)		# t0 = room on top of the stack
	sra	$t2, $t0, 5		# row
	andi	$t3, $t0, 31		# col
	la	$t4, mg_cand
	li	$t5, 0			# candidates found
	slti	$t6, $t2, 3		# up two rows?
	bnez	$t6, mg_m_down
	li	$a0, -64
	jal	mg_try
mg_m_down:
	slti	$t6, $t2, 28		# down two rows?
	beqz	$t6, mg_m_left
	li	$a0, 64
	jal	mg_try
mg_m_left:
	slti	$t6, $t3, 3
	bnez	$t6, mg_m_right
	li	$a0, -2
	jal	mg_try
mg_m_right:
	slti	$t6, $t3, 28
	beqz	$t6, mg_m_pick
	li	$a0, 2
	jal	mg_try
mg_m_pick:
	bnez	$t5, mg_m_carve
	addiu	$t8, $t8, -1		# dead end: back up
	j	mg_m_loop
mg_m_carve:
	li	$v0, 42			# pick one candidate at random
	li	$a0, 0
	move	$a1, $t5
	syscall
	sll	$a0, $a0, 2
	la	$t4, mg_cand
	addu	$t4, $t4, $a0
	lw	$t6, 0($t4)		# t6 = offset to the new room
	sra	$t7, $t6, 1		# half of it: the wall in between
	addu	$t7, $t7, $t0
	sll	$t7, $t7, 2
	li	$t1, 1
	sw	$t1, terrain($t7)
	addu	$t6, $t6, $t0		# new room
	sll	$t7, $t6, 2
	sw	$t1, terrain($t7)
	sll	$t1, $t8, 2		# push it
	addu	$t1, $t1, $t9
	sw	$t6, 0($t1)
	addiu	$t8, $t8, 1
	j	mg_m_loop
mg_m_done:
	li	$t0, 33
	sw	$t0, maze_start
	li	$t0, 957		# (29,29)
	sw	$t0, maze_goal
	lw	$ra, 0($sp)
	addiu	$sp, $sp, 4
	jr	$ra

# mg_try(a0 = offset): if room t0 + a0 is still wall, add a0 to the
# candidates (t4 = next slot, t5 = count). Called only from mg_maze, which
# keeps its loop state in $t registers this routine doesn't touch.
mg_try:
	addu	$t6, $t0, $a0
	sll	$t6, $t6, 2
	lw	$t7, terrain($t6)
	bgez	$t7, mg_t_done		# already carved
	sw	$a0, 0($t4)
	addiu	$t4, $t4, 4
	addiu	$t5, $t5, 1
mg_t_done:
	jr	$ra
