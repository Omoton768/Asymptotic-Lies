# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure_mo.asm: rung 6, packed cells in Morton (Z-order) with rung 4's frontiers.
# harness/compare.py and harness/ablation.py run it (see src/variants.md).

	.include "consts.asm"
	.include "build_batch.asm"
	.include "variant_pk.asm"
	.include "layout_morton.asm"
	.include "measure_main.asm"
	.include "modules_packed.asm"
