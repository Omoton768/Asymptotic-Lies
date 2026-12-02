# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# trace.asm: the correctness build, measure.asm with build_trace.asm. It prints each
# expanded cell ("e <cell>") and the path ("p <cell>") for harness/compare.py to diff
# against the Python reference, so don't take instruction counts from it.
#   java -jar Mars4_5.jar nc src/trace.asm pa astar src/mazes/weighted.bin

	.include "consts.asm"
	.include "build_trace.asm"
	.include "variant_base.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
