# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# t_corners.asm: smoke test for draw_cell.
#
# Order: .data, imageBuffer first; main; exit; then .include "../render.asm".
# (render.asm's rend_cell reads the state arrays, so a maze and data.asm are
# included too; this test only calls rend_cell_addr and rend_draw_cell.)
# Draw cells 0, 31, 992, 1023 and 33, each a different color. Before running,
# write down which color belongs on which corner and hand-compute each cell's
# expected top-left address.
#
# Expected (top-left pixel = 0x10010000 + (row << 14) + (col << 5)):
#   cell    0  (row  0, col  0)  red     top-left corner       0x10010000
#   cell   31  (row  0, col 31)  green   top-right of the grid 0x100103e0
#   cell  992  (row 31, col  0)  blue    bottom-left corner    0x1008c000
#   cell 1023  (row 31, col 31)  yellow  bottom-right of grid  0x1008c3e0
#   cell   33  (row  1, col  1)  white   one cell in diagonally 0x10014020
# The grid is the left 256x256 of the 512x256 display, so cells 31 and 1023
# sit in the middle of the display's width, not at its right edge.
#
# Pass when:
#   - the address your code computes (print with syscall 34) matches your hand number
#     (this program prints both and says OK or MISMATCH)
#   - Instruction Statistics shows exactly 64 (8x8) or 49 (7x7) memory ops per call
#     (we draw 7x7: 5 calls -> 245 stores)
#   - every color lands where you predicted

	.include "../consts.asm"
	.data
imageBuffer:	.space 0x80000
	.include "../mazes/empty.asm"
	.include "../data.asm"
t_cells:	.word 0, 31, 992, 1023, 33
t_colors:	.word 0x00FF0000, 0x0000FF00, 0x000000FF, 0x00FFFF00, 0x00FFFFFF
t_expect:	.word 0x10010000, 0x100103E0, 0x1008C000, 0x1008C3E0, 0x10014020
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
