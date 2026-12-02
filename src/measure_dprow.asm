# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure_dprow.asm: a side rung, the unbatched baseline plus the rolling-row DP alone.
# python3 harness/ablation.py --side runs it (see src/variants.md).

	.include "consts.asm"
	.include "build_measure.asm"
	.include "variant_dprow.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
