# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure_batch.asm: rung 1, measure.asm except that build_batch.asm makes one call
# to the step routine run the whole search. Comparing the two shows what the
# per-step call costs; python3 harness/compare.py --measure --cache runs both.

	.include "consts.asm"
	.include "build_batch.asm"
	.include "variant_base.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
