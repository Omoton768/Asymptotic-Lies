# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure_pk.asm: rung 5, packed cells (row-major) with rung 4's frontiers.
# harness/compare.py and harness/ablation.py run it (see src/variants.md).

	.include "consts.asm"
	.include "build_batch.asm"
	.include "variant_pk.asm"
	.include "layout_rowmajor.asm"
	.include "measure_main.asm"
	.include "modules_packed.asm"
