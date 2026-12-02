# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure_batch.asm: the measurement build with build_batch.asm's STEP_LOOP:
# one call to the step routine runs the whole search (see build_batch.asm).
# Same arguments and output as measure.asm. Compare the two to see what the
# per-step call costs:
#   java -jar Mars4_5.jar nc ic src/measure.asm pa bfs src/mazes/empty.bin
#   java -jar Mars4_5.jar nc ic src/measure_batch.asm pa bfs src/mazes/empty.bin
# (python3 harness/compare.py --measure --cache does it for every case.)

	.include "consts.asm"
	.include "build_batch.asm"
	.include "variant_base.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
