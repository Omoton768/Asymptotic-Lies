# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# modules_soa.asm: the code modules of every measurement build that keeps the
# per-cell state in separate arrays (gscore, parent, closed). Included last by
# the entry file. Modules a build doesn't select (variant_*.asm) are assembled
# but never called; their data sits after data.asm's, so it moves nothing the
# baseline measures.

	.include "search.asm"
	.include "queue.asm"
	.include "stack.asm"
	.include "heap.asm"
	.include "heap4.asm"
	.include "deque.asm"
	.include "dial.asm"
	.include "dp.asm"
	.include "dp_rolling.asm"
	.include "fileio.asm"
