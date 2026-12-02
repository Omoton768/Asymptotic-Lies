# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure.asm: the baseline measurement build (rung 0 in src/variants.md). Arrays
# sit at the same addresses as in demo.asm, but there's no drawing, input or stats.
# Arguments and output are listed in measure_main.asm. From the repo root:
#   java -jar Mars4_5.jar nc ic src/measure.asm pa dijkstra src/mazes/weighted.bin
#   java -jar Mars4_5.jar nc ic src/measure.asm pa dijkstra src/mazes/weighted.bin base
# The search's own instruction count is the first number minus the second.
# In the GUI, reset the Instruction Counter and Data Cache Simulator before every run.

	.include "consts.asm"
	.include "build_measure.asm"
	.include "variant_base.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
