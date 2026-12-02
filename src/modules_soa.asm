# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# modules_soa.asm: code modules for the measure and trace builds that keep per-cell
# state in separate arrays (gscore, parent, closed). Include it last.
# Modules a variant doesn't use are never called, and their data lands after
# data.asm's, so the baseline's arrays don't move.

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
