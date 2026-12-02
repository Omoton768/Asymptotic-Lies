// Microarchitecture profiler for one headless MARS run. MarsCache loads it
// when it is given any of the flags below.
//
// It watches the same run as MarsCache's Cache in more detail: a 3C split of the L1
// misses, an optional L2 and next-line prefetcher, a gshare branch predictor, and cycle
// estimates. It only adds memory observers, so the run's output doesn't change.
//
// Build it with MarsCache.java from the repo root, then run, for example:
//   javac -nowarn -cp Mars4_5.jar -d harness/build harness/ArchProfiler.java harness/MarsCache.java
//   java -Djava.awt.headless=true -cp Mars4_5.jar:harness/build MarsCache \
//        -c 8,4,1 --profile 8,4,1 --l2 32,4 src/measure.asm pa dijkstra src/mazes/weighted.bin
//
// Flags (any one turns the profiler on):
//   --profile SETS,BLOCKWORDS,WAYS   the LRU L1, placed like Cache, default 8,4,1 as in MARS.
//        It takes sets where -c takes blocks, so -c 64,4,4 is --profile 16,4,4.
//   --l2 SETS,WAYS   a non-inclusive LRU L2, same block size, used only on L1 demand misses
//   --prefetch   on an L1 demand miss to line X, also fill X+1 in the L1 and L2 if it's
//        missing. Prefetches don't count as accesses, hits or misses.
//   --window BEGIN,END | all   count from the first fetch of BEGIN up to, not including,
//        the next fetch of END, or to the end of the run. The default m_loop,m_report
//        is the search loop in src/measure_main.asm.
//   --flush   reset the caches, the 3C state and the predictor when the window opens,
//        so it starts cold instead of warm
//   --step LABEL | none   each fetch of LABEL in the window starts a new step. The
//        default is srch_s_pop, or none if the program doesn't have it.
//   --pen L1,DRAM,BRANCH   cycles for an L2 lookup, a memory trip and a mispredict,
//        default 12,100,15
//
// Output is one line, "profile=" and a JSON object. The caches and predictor see the
// whole run, but only the window is counted.
//   ic              instructions, counted like MARS's Instruction Counter, which skips a
//                   fetch at the same address as the one before (a branch to itself)
//   mem             data accesses, the same stream Cache.update sees
//   reads, writes, l1_hits, l1_misses   both pairs sum to mem
//   read_misses, write_misses           they sum to l1_misses
//   compulsory, conflict, capacity
//                   each L1 miss is one of these: compulsory on a line's first demand
//                   reference in the run (in the window, with --flush), else conflict if
//                   a fully associative LRU cache of the same size hit, else capacity
//   set_misses      L1 misses per set
//   l2_hits, l2_misses   one lookup per L1 demand miss, 0 without --l2
//   prefetches, prefetch_useful   lines prefetched into the L1, and how many of them
//                   got a demand hit before eviction
//   evicted_lines, util_pct   valid L1 lines evicted, and the percent of their words
//                   that demand accesses touched (null if none were evicted)
//   branches, branch_mispred, bp_acc   conditional branches, gshare mispredictions and
//                   accuracy in percent (null with no branches). Gshare uses 256 two-bit
//                   counters starting at 1, an 8-bit history (newest in bit 0) and index
//                   ((pc >> 2) ^ history) & 0xFF. Taken means the next fetch isn't pc + 4.
//   jalr, jr        indirect jumps (opcode 0, funct 9 or 8)
//   cycles          ic + l1_misses * (L1 with --l2, else DRAM) + l2_misses * DRAM
//                   + branch_mispred * BRANCH
//   steps, p50_step, p95_step, p99_step, max_step, mean_step   completed steps, and
//                   the nearest-rank percentiles, max and mean of their cycles (0 if none)
//   l1, l2, prefetch, window, window_opened, window_closed, flush, step, penalties
//                   the configuration, and whether the window opened and closed

import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Observable;
import java.util.Observer;

import mars.Globals;
import mars.MIPSprogram;
import mars.ProgramStatement;
import mars.assembler.Symbol;
import mars.mips.hardware.AccessNotice;
import mars.mips.hardware.AddressErrorException;
import mars.mips.hardware.Memory;
import mars.mips.hardware.MemoryAccessNotice;

public class ArchProfiler implements MarsCache.Profiler {

    /** No address: never equal to a text fetch (those are 0x00400000 and up). */
    private static final int NONE = -1;

    /** Instruction kinds, cached per text word (0 = not decoded yet). */
    private static final byte K_OTHER = 1, K_BRANCH = 2, K_JR = 3, K_JALR = 4;

    /**
     * One set-associative LRU cache level, placed like Cache (set = line % sets,
     * tag = line / sets). Fills take a set's first empty block and only clear() empties
     * any, so a lookup can stop at the first empty one. Clock stamps never tie, so
     * without prefetches it evicts exactly what Cache does.
     */
    static final class Level {
        final int sets, ways, blockWords, maskLongs;
        final boolean[] valid;
        final int[] tag;
        final long[] lastUse;
        final long[] mask;        // L1 only: words touched by demand accesses, maskLongs per block
        final boolean[] prefetched;  // L1 only: filled by the prefetcher and not hit since
        long clock;

        Level(int sets, int ways, int blockWords, boolean track) {
            this.sets = sets;
            this.ways = ways;
            this.blockWords = blockWords;
            int blocks = sets * ways;
            valid = new boolean[blocks];
            tag = new int[blocks];
            lastUse = new long[blocks];
            maskLongs = (blockWords + 63) / 64;
            mask = track ? new long[blocks * maskLongs] : null;
            prefetched = track ? new boolean[blocks] : null;
        }

        /** The block holding this line, or -1. */
        int find(int line) {
            int t = line / sets, first = (line % sets) * ways;
            for (int b = first; b < first + ways; b++) {
                if (!valid[b]) return -1;          // valid blocks come first: not here
                if (tag[b] == t) return b;
            }
            return -1;
        }

        void touch(int b) { lastUse[b] = ++clock; }

        /** Where a fill of this line goes: the set's first empty block, else its LRU block. */
        int victim(int line) {
            int first = (line % sets) * ways, v = first;
            for (int b = first; b < first + ways; b++) {
                if (!valid[b]) return b;
                if (lastUse[b] < lastUse[v]) v = b;
            }
            return v;
        }

        void install(int b, int line) {
            valid[b] = true;
            tag[b] = line / sets;
            lastUse[b] = ++clock;
        }

        void clear() { Arrays.fill(valid, false); }
    }

    /** The 3C shadow cache. It gets the same demand accesses and prefetches as the L1. */
    static final class Shadow extends LinkedHashMap<Integer, Boolean> {
        final int capacity;

        Shadow(int capacity) {
            super(16, 0.75f, true);
            this.capacity = capacity;
        }

        @Override
        protected boolean removeEldestEntry(Map.Entry<Integer, Boolean> eldest) {
            return size() > capacity;
        }

        /** A demand access: true on a hit. A miss inserts the line, evicting the LRU one. */
        boolean access(int line) {
            if (get(line) != null) return true;    // get() moves it to most recently used
            put(line, Boolean.TRUE);
            return false;
        }

        /** A prefetch: insert if absent; a line already here keeps its place. */
        void prefetch(int line) {
            if (!containsKey(line)) put(line, Boolean.TRUE);
        }
    }

    // ---- configuration --------------------------------------------------------
    private int l1Sets = 8, blockWords = 4, l1Ways = 1;
    private int l2Sets, l2Ways;                       // 0 = no L2
    private boolean prefetch, flush;
    private String beginLabel = "m_loop", endLabel = "m_report";   // both null = all
    private String stepLabel = "srch_s_pop";
    private boolean stepGiven;                        // --step named a label: it must exist
    private int penL1 = 12, penDram = 100, penBranch = 15;

    // ---- model state (updated on the whole run) -------------------------------
    private Level l1, l2;
    private Shadow shadow;
    private final HashSet<Integer> seen = new HashSet<>();
    private final byte[] pht = new byte[256];
    private int history;
    private int beginAddr = NONE, endAddr = NONE, stepAddr = NONE;
    private boolean open, opened, closed;
    private int lastFetch = 0;                        // Instruction Counter's lastAddress
    private int branchPc = NONE;                      // a conditional branch waiting for its outcome
    private boolean branchInWindow;
    private byte[] kinds = new byte[4096];

    // ---- counts (window only) -------------------------------------------------
    private long ic, mem, reads, writes, l1Hits, l1Misses, readMisses, writeMisses;
    private long compulsory, conflict, capacity, l2Hits, l2Misses, prefetches, prefetchUseful;
    private long evictedLines, wordsUsed, branches, mispred, jalr, jr, cycles;
    private long[] setMisses;
    private long[] stepCycles = new long[1024];
    private int steps;
    private boolean stepStarted;
    private long stepStart;

    /** opts: the profiler flags in command-line order, each value right after its flag. */
    public ArchProfiler(List<String> opts) {
        for (int i = 0; i < opts.size(); i++) {
            String f = opts.get(i);
            if (f.equals("--prefetch")) { prefetch = true; continue; }
            if (f.equals("--flush")) { flush = true; continue; }
            if (i + 1 >= opts.size()) throw new IllegalArgumentException(f + " needs a value");
            String v = opts.get(++i);
            switch (f) {
                case "--profile": {
                    int[] p = numbers(f, v, 3, 1);
                    l1Sets = p[0];
                    blockWords = p[1];
                    l1Ways = p[2];
                    break;
                }
                case "--l2": {
                    int[] p = numbers(f, v, 2, 1);
                    l2Sets = p[0];
                    l2Ways = p[1];
                    break;
                }
                case "--window":
                    if (v.equals("all")) {
                        beginLabel = endLabel = null;
                    } else {
                        String[] be = v.split(",", -1);
                        if (be.length != 2 || be[0].isEmpty() || be[1].isEmpty())
                            throw new IllegalArgumentException("--window takes BEGIN,END or all, not " + v);
                        beginLabel = be[0];
                        endLabel = be[1];
                    }
                    break;
                case "--step":
                    stepLabel = v.equals("none") ? null : v;
                    stepGiven = true;
                    break;
                case "--pen": {
                    int[] p = numbers(f, v, 3, 0);
                    penL1 = p[0];
                    penDram = p[1];
                    penBranch = p[2];
                    break;
                }
                default:
                    throw new IllegalArgumentException("unknown profiler flag " + f);
            }
        }
        checkSize("--profile", l1Sets, l1Ways);
        if (l2Sets > 0) checkSize("--l2", l2Sets, l2Ways);
    }

    /** Parses v as exactly n comma-separated ints, each at least min, or throws. */
    private static int[] numbers(String flag, String v, int n, int min) {
        String[] parts = v.split(",", -1);
        if (parts.length != n) throw new IllegalArgumentException(flag + " takes " + n + " comma-separated numbers, not " + v);
        int[] out = new int[n];
        for (int k = 0; k < n; k++) {
            try {
                out[k] = Integer.parseInt(parts[k].trim());
            } catch (NumberFormatException e) {
                throw new IllegalArgumentException(flag + ": not a number: " + parts[k]);
            }
            if (out[k] < min) throw new IllegalArgumentException(flag + ": " + parts[k] + " is below " + min);
        }
        return out;
    }

    /** At most 16 MB of simulated cache (the program's whole data is about 1 MB). */
    private void checkSize(String flag, int sets, int ways) {
        if ((long) sets * ways * blockWords > (1L << 22))
            throw new IllegalArgumentException(flag + ": more than 16 MB of cache");
    }

    /** After assembly, before the run: find the labels and start observing memory. */
    public void attach(MIPSprogram code) throws AddressErrorException {
        if (Globals.getSettings().getDelayedBranchingEnabled())
            throw new IllegalStateException("MARS's delayed branching setting is on, so a branch's next fetch is "
                    + "its delay slot and taken/not taken can't be read from it. Turn it off in the MARS GUI "
                    + "(Settings) first.");
        if (beginLabel == null) {
            open = opened = true;
        } else {
            beginAddr = textLabel(code, beginLabel, true);
            endAddr = textLabel(code, endLabel, true);
        }
        if (stepLabel != null) {
            stepAddr = textLabel(code, stepLabel, stepGiven);
            if (stepAddr == NONE) stepLabel = null;           // the default, and this program lacks it
        }
        l1 = new Level(l1Sets, l1Ways, blockWords, true);
        if (l2Sets > 0) l2 = new Level(l2Sets, l2Ways, blockWords, false);
        shadow = new Shadow(l1Sets * l1Ways);
        setMisses = new long[l1Sets];
        Arrays.fill(pht, (byte) 1);
        Globals.memory.addObserver(new Observer() {
            public void update(Observable o, Object arg) {
                AccessNotice n = (AccessNotice) arg;
                if (!n.accessIsFromMIPS() || n.getAccessType() != AccessNotice.READ) return;
                fetch(((MemoryAccessNotice) n).getAddress());
            }
        }, Memory.textBaseAddress, Memory.textLimitAddress);
        Globals.memory.addObserver(new Observer() {
            public void update(Observable o, Object arg) {
                AccessNotice n = (AccessNotice) arg;
                if (!n.accessIsFromMIPS()) return;          // the filter Cache.update uses
                data(((MemoryAccessNotice) n).getAddress(), n.getAccessType() == AccessNotice.WRITE);
            }
        }, Memory.dataSegmentBaseAddress, Memory.stackBaseAddress);
    }

    /** A text label's address; NONE if it's missing and not required. */
    private static int textLabel(MIPSprogram code, String name, boolean required) {
        Symbol s = code.getLocalSymbolTable().getSymbol(name);
        if (s == null) s = Globals.symbolTable.getSymbol(name);     // .globl labels (main) live here
        if (s == null) {
            if (required)
                throw new IllegalArgumentException("no label " + name + " in the program (--window BEGIN,END "
                        + "or --window all, --step LABEL or --step none)");
            return NONE;
        }
        if (s.getType() == Symbol.DATA_SYMBOL)
            throw new IllegalArgumentException(name + " labels data; window and step labels must label instructions");
        return s.getAddress();
    }

    // ---- the fetch stream -----------------------------------------------------
    // MARS fetches an instruction, runs its data accesses, then fetches the next one,
    // so at a fetch the previous instruction is done and its branch outcome is known.

    private void fetch(int pc) {
        if (branchPc != NONE) resolve(pc);           // charged to the branch's own window and step
        if (!open && !closed && pc == beginAddr) {
            open = opened = true;
            if (flush) coldStart();
        } else if (open && pc == endAddr) {
            open = false;
            closed = true;
        }
        if (open && pc == stepAddr) {
            if (stepStarted) addStep(cycles - stepStart);
            stepStarted = true;
            stepStart = cycles;
        }
        boolean counts = pc != lastFetch;           // Instruction Counter's repeated-address rule
        lastFetch = pc;
        if (open && counts) {
            ic++;
            cycles++;
        }
        byte k = kind(pc);
        if (k == K_BRANCH) {
            branchPc = pc;
            branchInWindow = open;
        } else if (open) {
            if (k == K_JR) jr++;
            else if (k == K_JALR) jalr++;
        }
    }

    /** The branch at branchPc went to pc: score the prediction, then train. */
    private void resolve(int pc) {
        boolean taken = pc != branchPc + 4;
        int i = ((branchPc >>> 2) ^ history) & 0xFF;
        boolean predicted = pht[i] >= 2;
        if (branchInWindow) {
            branches++;
            if (predicted != taken) {
                mispred++;
                cycles += penBranch;
            }
        }
        if (taken) {
            if (pht[i] < 3) pht[i]++;
        } else if (pht[i] > 0) {
            pht[i]--;
        }
        history = ((history << 1) | (taken ? 1 : 0)) & 0xFF;
        branchPc = NONE;
    }

    private void coldStart() {
        l1.clear();
        if (l2 != null) l2.clear();
        shadow.clear();
        seen.clear();
        Arrays.fill(pht, (byte) 1);
        history = 0;
    }

    private byte kind(int pc) {
        int i = (pc - Memory.textBaseAddress) >>> 2;
        if (i < kinds.length && kinds[i] != 0) return kinds[i];
        byte k = K_OTHER;
        try {
            ProgramStatement st = Globals.memory.getStatementNoNotify(pc);
            if (st != null) {
                int w = st.getBinaryStatement();
                int op = w >>> 26, rt = (w >>> 16) & 31, funct = w & 63;
                if (op >= 4 && op <= 7) k = K_BRANCH;                     // beq bne blez bgtz
                else if (op == 1 && (rt == 0 || rt == 1 || rt == 16 || rt == 17))
                    k = K_BRANCH;                                         // bltz bgez bltzal bgezal
                else if (op == 0 && funct == 8) k = K_JR;
                else if (op == 0 && funct == 9) k = K_JALR;
            }
        } catch (AddressErrorException e) {
            // not a text address: leave it K_OTHER
        }
        if (i >= kinds.length) kinds = Arrays.copyOf(kinds, Math.max(i + 1, 2 * kinds.length));
        kinds[i] = k;
        return k;
    }

    private void addStep(long c) {
        if (steps == stepCycles.length) stepCycles = Arrays.copyOf(stepCycles, 2 * steps);
        stepCycles[steps++] = c;
    }

    // ---- the data stream ------------------------------------------------------

    /** One data access by the program: L1, 3C class, L2, then the prefetch. */
    private void data(int address, boolean write) {
        boolean in = open;
        int wordAddr = address / 4;                 // Cache's math: data addresses are below 0x80000000
        int line = wordAddr / blockWords;
        int word = wordAddr % blockWords;
        if (in) {
            mem++;
            if (write) writes++;
            else reads++;
        }
        boolean firstRef = seen.add(line);
        boolean shadowHit = shadow.access(line);
        int b = l1.find(line);
        if (b >= 0) {
            l1.touch(b);
            markWord(b, word);
            if (l1.prefetched[b]) {
                l1.prefetched[b] = false;
                if (in) prefetchUseful++;
            }
            if (in) l1Hits++;
            return;
        }
        if (in) {
            l1Misses++;
            setMisses[line % l1Sets]++;
            if (write) writeMisses++;
            else readMisses++;
            if (firstRef) compulsory++;
            else if (shadowHit) conflict++;
            else capacity++;
            cycles += l2 != null ? penL1 : penDram;
        }
        markWord(fillL1(line, in, false), word);
        if (l2 != null) {
            int b2 = l2.find(line);
            if (b2 >= 0) {
                l2.touch(b2);
                if (in) l2Hits++;
            } else {
                if (in) {
                    l2Misses++;
                    cycles += penDram;
                }
                l2.install(l2.victim(line), line);
            }
        }
        if (prefetch) {
            int next = line + 1;
            if (l1.find(next) < 0) {
                fillL1(next, in, true);
                if (in) prefetches++;
            }
            if (l2 != null && l2.find(next) < 0) l2.install(l2.victim(next), next);
            shadow.prefetch(next);
        }
    }

    /** Put a line in the L1, counting the eviction it causes. Returns its block. */
    private int fillL1(int line, boolean in, boolean byPrefetch) {
        int b = l1.victim(line);
        int base = b * l1.maskLongs;
        if (l1.valid[b] && in) {
            evictedLines++;
            for (int k = 0; k < l1.maskLongs; k++) wordsUsed += Long.bitCount(l1.mask[base + k]);
        }
        Arrays.fill(l1.mask, base, base + l1.maskLongs, 0L);
        l1.install(b, line);
        l1.prefetched[b] = byPrefetch;
        return b;
    }

    private void markWord(int b, int word) {
        l1.mask[b * l1.maskLongs + (word >>> 6)] |= 1L << (word & 63);
    }

    // ---- the report -----------------------------------------------------------

    /** The JSON object MarsCache prints after "profile=". */
    public String report() {
        long expected = ic + l1Misses * (l2 != null ? penL1 : penDram) + l2Misses * penDram + mispred * penBranch;
        if (expected != cycles)                       // the running total must match the formula
            throw new IllegalStateException("cycle bookkeeping is off: " + cycles + " vs " + expected);
        long[] sorted = Arrays.copyOf(stepCycles, steps);
        Arrays.sort(sorted);
        long sum = 0;
        for (long c : sorted) sum += c;

        StringBuilder j = new StringBuilder("{");
        put(j, "ic", ic);
        put(j, "mem", mem);
        put(j, "reads", reads);
        put(j, "writes", writes);
        put(j, "l1_hits", l1Hits);
        put(j, "l1_misses", l1Misses);
        put(j, "read_misses", readMisses);
        put(j, "write_misses", writeMisses);
        put(j, "compulsory", compulsory);
        put(j, "conflict", conflict);
        put(j, "capacity", capacity);
        StringBuilder sm = new StringBuilder("[");
        for (int s = 0; s < setMisses.length; s++) sm.append(s == 0 ? "" : ",").append(setMisses[s]);
        put(j, "set_misses", sm.append(']'));
        put(j, "l2_hits", l2Hits);
        put(j, "l2_misses", l2Misses);
        put(j, "prefetches", prefetches);
        put(j, "prefetch_useful", prefetchUseful);
        put(j, "evicted_lines", evictedLines);
        put(j, "util_pct", evictedLines == 0 ? null : pct(wordsUsed, evictedLines * blockWords));
        put(j, "branches", branches);
        put(j, "branch_mispred", mispred);
        put(j, "bp_acc", branches == 0 ? null : pct(branches - mispred, branches));
        put(j, "jalr", jalr);
        put(j, "jr", jr);
        put(j, "cycles", cycles);
        put(j, "steps", steps);
        put(j, "p50_step", rank(sorted, 50));
        put(j, "p95_step", rank(sorted, 95));
        put(j, "p99_step", rank(sorted, 99));
        put(j, "max_step", steps == 0 ? 0 : sorted[steps - 1]);
        put(j, "mean_step", steps == 0 ? "0" : String.format(Locale.ROOT, "%.2f", (double) sum / steps));
        put(j, "l1", "[" + l1Sets + "," + blockWords + "," + l1Ways + "]");
        put(j, "l2", l2 == null ? null : "[" + l2Sets + "," + l2Ways + "]");
        put(j, "prefetch", prefetch);
        put(j, "window", beginLabel == null ? "\"all\"" : "\"" + beginLabel + "," + endLabel + "\"");
        put(j, "window_opened", opened);
        put(j, "window_closed", closed);
        put(j, "flush", flush);
        put(j, "step", stepLabel == null ? null : "\"" + stepLabel + "\"");
        put(j, "penalties", "[" + penL1 + "," + penDram + "," + penBranch + "]");
        return j.append('}').toString();
    }

    /** Appends "key":value; value is already JSON text (null prints null). */
    private static void put(StringBuilder j, String key, Object value) {
        if (j.length() > 1) j.append(',');
        j.append('"').append(key).append("\":").append(value);
    }

    private static String pct(long part, long whole) {
        return String.format(Locale.ROOT, "%.2f", 100.0 * part / whole);
    }

    /** Nearest rank: the value at rank ceil(p * n / 100), 1-based, of the sorted values; 0 if none. */
    private static long rank(long[] sorted, int p) {
        int n = sorted.length;
        if (n == 0) return 0;
        long r = ((long) p * n + 99) / 100;
        return sorted[(int) r - 1];
    }
}
