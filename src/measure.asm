# Asymptotic Lies (grid world) | COMP 3350 | Dane Miller, Dylan Didier
# AI use: [fill in before submitting]
#
# measure.asm: entry point for the measurement build. No drawing, input or stats.
#
# Same order as demo.asm, except:
#   - includes "build_measure.asm" (same macro names, empty bodies)
#   - keeps imageBuffer first anyway, so every array sits at the same address as in demo
#   - includes only search, queue, stack, heap, deque, dp, fileio
# The body (data, main, module includes) is in measure_main.asm, shared with
# trace.asm, which differs only in its macro file.
#
# main: read program args ($a1 = argv), run_init, call the step routine until
#       done, report counters, exit. Arguments are documented in measure_main.asm.
# Headless (from the repo root):
#   java -jar Mars4_5.jar nc ic src/measure.asm pa dijkstra src/mazes/weighted.bin
#   java -jar Mars4_5.jar nc ic src/measure.asm pa dijkstra src/mazes/weighted.bin base
# The search's own instruction count is the first number minus the second.
# GUI: reset Instruction Counter / Data Cache Simulator before every run.

	.include "consts.asm"
	.include "build_measure.asm"
	.include "variant_base.asm"
	.include "measure_main.asm"
	.include "modules_soa.asm"
