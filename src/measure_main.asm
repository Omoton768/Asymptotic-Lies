# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure_main.asm: body shared by measure.asm and trace.asm. Never open this
# file on its own: the entry file includes consts.asm and a build_*.asm first.
#
# Program arguments (MARS: "pa" on the command line, or Settings ->
# "Program arguments provided to MIPS program" in the GUI):
#     <algorithm> [maze.bin] [rd] [base]
#   algorithm  bfs dfs dijkstra astar greedy 01bfs dp      (default bfs)
#   maze.bin   load this maze instead of the one included below
#   rd         right/down moves only (for the DP head-to-head)
#   base       set up, then stop before the first step. Subtract a base run's
#              instruction count from a normal run's to get the search alone.
#
# Output, one line:
#   algo=<arg> moves=<4way|rightdown> status=<found|nopath> expanded=N peak=N steps=N cost=N
#
# Same data order as demo.asm, so every array sits at the same address.

	.data
imageBuffer:	.space DISP_BYTES		# keep first even though nothing is drawn
	.include "mazes/loops.asm"	# default maze; a maze.bin argument replaces it
	.include "data.asm"
m_s_algo:	.asciiz "algo="
m_s_moves:	.asciiz " moves="
m_s_status:	.asciiz " status="
m_s_exp:	.asciiz " expanded="
m_s_peak:	.asciiz " peak="
m_s_steps:	.asciiz " steps="
m_s_cost:	.asciiz " cost="
m_s_v:		.asciiz " v="
m_s_e:		.asciiz " e="
m_s_pops:	.asciiz " pops="
m_s_scans:	.asciiz " scans="
m_s_sifts:	.asciiz " sifts="
m_s_4way:	.asciiz "4way"
m_s_rd:		.asciiz "rightdown"
m_s_running:	.asciiz "running"
m_s_found:	.asciiz "found"
m_s_nopath:	.asciiz "nopath"
m_arg_rd:	.asciiz "rd"
m_arg_base:	.asciiz "base"
m_err_algo:	.asciiz "error: unknown algorithm: "
m_err_maze:	.asciiz "error: cannot load maze file: "
	.align 2
m_status_tab:	.word m_s_running, m_s_found, m_s_nopath

	.text
	.globl main
main:
	move	$s0, $a0		# argc (MARS leaves it 0 when there are no arguments)
	move	$s1, $a1		# argv
	li	$s2, A_BFS		# algorithm
	li	$s3, 0			# 1 = base run
	sw	$zero, srch_moves
	blez	$s0, m_go

	lw	$s5, 0($s1)		# argv[0]: algorithm name
	move	$a0, $s5
	jal	m_find_algo
	bltz	$v0, m_bad_algo
	move	$s2, $v0
	li	$s4, 1
m_args:
	bge	$s4, $s0, m_go
	sll	$t0, $s4, 2
	addu	$t0, $t0, $s1
	lw	$s5, 0($t0)		# argv[i]
	move	$a0, $s5
	la	$a1, m_arg_rd
	jal	m_streq
	beqz	$v0, m_not_rd
	li	$t0, 1
	sw	$t0, srch_moves
	j	m_next_arg
m_not_rd:
	move	$a0, $s5
	la	$a1, m_arg_base
	jal	m_streq
	beqz	$v0, m_maze_arg
	li	$s3, 1
	j	m_next_arg
m_maze_arg:
	move	$a0, $s5
	jal	fio_load_maze
	bltz	$v0, m_bad_maze
m_next_arg:
	addiu	$s4, $s4, 1
	j	m_args

m_go:
	move	$a0, $s2
	jal	algo_select
	jal	run_init
	TRACE_GRAPH			# trace build: count V and E (empty elsewhere)
	bnez	$s3, m_report		# base run: stop before the first step
m_loop:					# the measured loop: identical for every algorithm
	lw	$t9, srch_stepfn
	jalr	$t9
	beqz	$v0, m_loop		# ST_RUNNING
m_report:
	TRACE_PATH
	la	$a0, m_s_algo
	jal	m_puts
	jal	srch_desc
	lw	$a0, D_ARG($v0)
	jal	m_puts
	la	$a0, m_s_moves
	jal	m_puts
	la	$a0, m_s_rd		# DP always moves right/down
	li	$t0, A_DP
	beq	$s2, $t0, m_rep_moves
	la	$a0, m_s_4way
	lw	$t0, srch_moves
	beqz	$t0, m_rep_moves
	la	$a0, m_s_rd
m_rep_moves:
	jal	m_puts
	la	$a0, m_s_status
	jal	m_puts
	lw	$t0, srch_status
	sll	$t0, $t0, 2
	lw	$a0, m_status_tab($t0)
	jal	m_puts
	la	$a0, m_s_exp
	lw	$a1, srch_expanded
	jal	m_put_kv
	la	$a0, m_s_peak
	lw	$a1, srch_frmax
	jal	m_put_kv
	la	$a0, m_s_steps
	lw	$a1, path_len
	jal	m_put_kv
	la	$a0, m_s_cost
	lw	$a1, path_cost
	jal	m_put_kv
	la	$a0, m_s_v		# operation counts: 0 in the measurement build,
	lw	$a1, graph_v		# whose COUNT and TRACE_GRAPH are empty
	jal	m_put_kv
	la	$a0, m_s_e
	lw	$a1, graph_e
	jal	m_put_kv
	la	$a0, m_s_pops
	lw	$a1, srch_pops
	jal	m_put_kv
	la	$a0, m_s_scans
	lw	$a1, srch_scans
	jal	m_put_kv
	la	$a0, m_s_sifts
	lw	$a1, srch_sifts
	jal	m_put_kv
	li	$v0, 11
	li	$a0, 10
	syscall
	li	$v0, 10
	syscall

m_bad_algo:
	la	$a0, m_err_algo
	j	m_die
m_bad_maze:
	la	$a0, m_err_maze
m_die:
	jal	m_puts
	move	$a0, $s5
	jal	m_puts
	li	$v0, 11
	li	$a0, 10
	syscall
	li	$v0, 17			# exit with code 1
	li	$a0, 1
	syscall

# m_puts(a0 = string). Leaf.
m_puts:
	li	$v0, 4
	syscall
	jr	$ra

# m_put_kv(a0 = label string, a1 = number). Leaf.
m_put_kv:
	li	$v0, 4
	syscall
	move	$a0, $a1
	li	$v0, 1
	syscall
	jr	$ra

# m_streq(a0, a1) -> v0 = 1 if the strings are equal. Leaf.
m_streq:
	lbu	$t0, 0($a0)
	lbu	$t1, 0($a1)
	bne	$t0, $t1, m_streq_no
	beqz	$t0, m_streq_yes
	addiu	$a0, $a0, 1
	addiu	$a1, $a1, 1
	j	m_streq
m_streq_yes:
	li	$v0, 1
	jr	$ra
m_streq_no:
	li	$v0, 0
	jr	$ra

# m_find_algo(a0 = name) -> v0 = algorithm id, or -1.
m_find_algo:
	addiu	$sp, $sp, -16
	sw	$ra, 12($sp)
	sw	$s0, 8($sp)
	sw	$s1, 4($sp)
	sw	$s2, 0($sp)
	move	$s0, $a0
	li	$s1, 0			# id
	la	$s2, algo_table
m_fa_loop:
	move	$a0, $s0
	lw	$a1, D_ARG($s2)
	jal	m_streq
	bnez	$v0, m_fa_hit
	addiu	$s1, $s1, 1
	addiu	$s2, $s2, 64
	slti	$t0, $s1, NALGOS
	bnez	$t0, m_fa_loop
	li	$v0, -1
	j	m_fa_done
m_fa_hit:
	move	$v0, $s1
m_fa_done:
	lw	$s2, 0($sp)
	lw	$s1, 4($sp)
	lw	$s0, 8($sp)
	lw	$ra, 12($sp)
	addiu	$sp, $sp, 16
	jr	$ra

	.include "search.asm"
	.include "queue.asm"
	.include "stack.asm"
	.include "heap.asm"
	.include "deque.asm"
	.include "dp.asm"
	.include "fileio.asm"
