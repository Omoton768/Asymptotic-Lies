# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# trace.asm: correctness build. Identical to measure.asm except for the macro
# file: build_trace.asm prints every expanded cell ("e <cell>") and the final
# path ("p <cell>") before the usual summary line. harness/compare.py runs this
# and diffs it against the Python reference. Don't take instruction counts
# from this build; printing isn't free.
#   java -jar Mars4_5.jar nc src/trace.asm pa astar src/mazes/weighted.bin

	.include "consts.asm"
	.include "build_trace.asm"
	.include "variant_base.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
