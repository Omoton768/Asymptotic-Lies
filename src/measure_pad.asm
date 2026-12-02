# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure_pad.asm: rung 2, batched build with padded arrays
# (python3 harness/compare.py and harness/ablation.py run it; see src/variants.md).

	.include "consts.asm"
	.include "build_batch.asm"
	.include "variant_pad.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
