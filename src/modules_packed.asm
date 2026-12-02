# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# modules_packed.asm: code modules for the packed-cell builds (rungs 5 and 6).
# search_packed.asm replaces search.asm (same entry points, one word per cell).
# dp.asm needs search.asm's arrays, so these builds use dp_rolling.asm.

	.include "search_packed.asm"
	.include "queue.asm"
	.include "stack.asm"
	.include "heap.asm"
	.include "heap4.asm"
	.include "deque.asm"
	.include "dial.asm"
	.include "dp_rolling.asm"
	.include "fileio.asm"
