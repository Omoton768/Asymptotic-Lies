# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# t_corners.asm: smoke test for draw_cell (rend_draw_cell) and rend_cell_addr.
# It draws five cells and prints each computed top-left address with OK or
# MISMATCH. Predict each color's spot and hand-compute the addresses first.
#
# Pass when every line says OK, the colors land where you predicted, and each
# call makes 100 stores (Instruction Statistics shows Memory = 515: 500 stores
# plus the test's 15 loads).
#
# It's laid out like demo.asm. render.asm refers to the state arrays, so a maze
# and data.asm come along.

	.include "../consts.asm"
	.include "../variant_base.asm"	# DATA_PAD, which data.asm needs
	.data
imageBuffer:	.space DISP_BYTES
	.include "../mazes/empty.asm"
	.include "../data.asm"
# Grid corners, then one cell in diagonally: red, green, blue, yellow, white.
# Expected top-left = 0x10010000 + row*22528 + col*44 (11x11-pixel cells).
# The grid is 352 pixels wide, so cells 31 and 1023 end 160 pixels short of
# the display's right edge.
t_cells:	.word 0, 31, 992, 1023, 33
t_colors:	.word 0x00FF0000, 0x0000FF00, 0x000000FF, 0x00FFFF00, 0x00FFFFFF
t_expect:	.word 0x10010000, 0x10010554, 0x100BA800, 0x100BAD54, 0x1001582C
t_s_cell:	.asciiz "cell "
t_s_got:	.asciiz "  addr "
t_s_want:	.asciiz "  expected "
t_s_ok:		.asciiz "  OK\n"
t_s_bad:	.asciiz "  MISMATCH\n"

	.text
	.globl main
main:
	li	$s0, 0			# test index 0..4
t_loop:
	sll	$s1, $s0, 2
	lw	$s2, t_cells($s1)	# cell
	li	$v0, 4
	la	$a0, t_s_cell
	syscall
	li	$v0, 1
	move	$a0, $s2
	syscall
	move	$a0, $s2
	jal	rend_cell_addr
	move	$s3, $v0		# computed address
	li	$v0, 4
	la	$a0, t_s_got
	syscall
	li	$v0, 34
	move	$a0, $s3
	syscall
	li	$v0, 4
	la	$a0, t_s_want
	syscall
	lw	$s4, t_expect($s1)
	li	$v0, 34
	move	$a0, $s4
	syscall
	la	$a0, t_s_ok
	beq	$s3, $s4, t_say
	la	$a0, t_s_bad
t_say:
	li	$v0, 4
	syscall
	move	$a0, $s2		# draw it
	lw	$a1, t_colors($s1)
	jal	rend_draw_cell
	addiu	$s0, $s0, 1
	slti	$t0, $s0, 5
	bnez	$t0, t_loop
	li	$v0, 10
	syscall

	.include "../render.asm"
