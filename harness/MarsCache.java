// Headless Data Cache Simulator for MARS 4.5.
//
// MarsCache.java runs a program like "java -jar Mars4_5.jar nc" does and counts
// data cache hits and misses, since MARS's own Data Cache Simulator only runs in
// the GUI. It sees the same accesses as the GUI tool (every data access the MIPS
// program makes from 0x10000000 up to the stack base) and uses the same model
// (CacheSimulator's AnyCache with LRU), so the numbers match the GUI's.
//
// Build and run (from the repo root):
//   javac -cp Mars4_5.jar -d harness/build harness/MarsCache.java
//   java -Djava.awt.headless=true -cp Mars4_5.jar:harness/build MarsCache \
//        [-c blocks,blockWords,setSize]... [-r] file.asm [pa arg...]
// Each -c adds a cache to the same run. With no -c you get 8,4,1, the GUI default
// (direct mapped, 8 blocks of 4 words).
//
// Output is the program's own output, then a line per cache and the instruction count:
//   cache=8x4w/1way accesses=N hits=N misses=N
//   instructions=N
// -r adds a line per data label for the first cache. An address counts toward the
// nearest label at or below it, and anything from 0x7F000000 up is the stack:
//   region=gscore accesses=N misses=N
//
// The flags below turn on the profiler in harness/ArchProfiler.java. It adds one
// last line, profile={...JSON...}, and leaves the lines above as they were.
//   --profile SETS,BLOCKWORDS,WAYS  the L1, given in sets, not blocks (default 8,4,1)
//   --l2 SETS,WAYS                  an L2, looked up only on an L1 demand miss
//   --prefetch                      next-line prefetch on each L1 demand miss
//   --window BEGIN,END | all        count from label BEGIN to END (default m_loop,m_report)
//   --flush                         empty the caches and predictor when the window opens
//   --step LABEL | none             each fetch of LABEL ends a step (default srch_s_pop)
//   --pen L1,DRAM,BRANCH            cycle penalties (default 12,100,15)
// ArchProfiler.java's header defines each flag and JSON field exactly. It's loaded by
// name, so this file still compiles alone, which compare.py relies on. To use the
// flags, build both:
//   javac -nowarn -cp Mars4_5.jar -d harness/build harness/ArchProfiler.java harness/MarsCache.java

import java.io.File;
import java.lang.reflect.InvocationTargetException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.TreeMap;
import java.util.Observable;
import java.util.Observer;

import mars.Globals;
import mars.MIPSprogram;
import mars.ProcessingException;
import mars.mips.hardware.AccessNotice;
import mars.mips.hardware.Memory;
import mars.mips.hardware.MemoryAccessNotice;
import mars.mips.hardware.RegisterFile;
import mars.simulator.ProgramArgumentList;
import mars.util.FilenameFinder;

public class MarsCache {

    /** What MarsCache calls on harness/ArchProfiler.java. */
    interface Profiler {
        /** After assembly, before the run: look up the labels, add the memory observers. */
        void attach(MIPSprogram code) throws Exception;

        /** After the run: the JSON object printed after "profile=". */
        String report();
    }

    /** Profiler flags that take a value; --prefetch and --flush take none. */
    static final List<String> PROFILE_VALUE_FLAGS = Arrays.asList("--profile", "--l2", "--window", "--step", "--pen");

    /** One cache, same placement and LRU replacement as MARS's AnyCache. */
    static final class Cache implements Observer {
        final int blocks, blockWords, setSize, sets;
        final boolean[] valid;
        final int[] tag;
        final long[] lastUse;
        long accesses, hits;
        HashMap<Integer, long[]> byWord;   // -r only: {accesses, misses} per word address

        Cache(int blocks, int blockWords, int setSize) {
            if (blocks % setSize != 0) throw new IllegalArgumentException("blocks must be a multiple of setSize");
            this.blocks = blocks;
            this.blockWords = blockWords;
            this.setSize = setSize;
            this.sets = blocks / setSize;
            valid = new boolean[blocks];
            tag = new int[blocks];
            lastUse = new long[blocks];
        }

        public void update(Observable o, Object arg) {
            AccessNotice n = (AccessNotice) arg;
            if (!n.accessIsFromMIPS()) return;      // same filter as the GUI tools
            access(((MemoryAccessNotice) n).getAddress());
        }

        void access(int address) {
            accesses++;
            long[] w = null;
            if (byWord != null) {
                w = byWord.computeIfAbsent(address & ~3, k -> new long[2]);
                w[0]++;
                w[1]++;                              // a miss unless the loop below finds a hit
            }
            // Signed division like MARS; fine because every address here is below 0x80000000.
            int set = address / 4 / blockWords % sets;
            int t = address / 4 / blockWords / sets;
            int first = set * setSize, last = first + setSize - 1;
            for (int b = first; b <= last; b++) {
                if (valid[b] && tag[b] == t) { hits++; lastUse[b] = accesses; if (w != null) w[1]--; return; }
                if (!valid[b]) { valid[b] = true; tag[b] = t; lastUse[b] = accesses; return; }
            }
            int victim = first;                      // set full: least recently used
            if (first != last) {
                long oldest = accesses;
                for (int b = first; b <= last; b++)
                    if (lastUse[b] < oldest) { oldest = lastUse[b]; victim = b; }
            }
            tag[victim] = t;
            lastUse[victim] = accesses;
        }

        String label() { return blocks + "x" + blockWords + "w/" + setSize + "way"; }
    }

    /** Counts instructions exactly like "java -jar Mars4_5.jar ic". */
    static final class InstructionCounter implements Observer {
        long count;
        private int lastAddress = 0;
        public void update(Observable o, Object arg) {
            AccessNotice n = (AccessNotice) arg;
            if (!n.accessIsFromMIPS() || n.getAccessType() != AccessNotice.READ) return;
            int a = ((MemoryAccessNotice) n).getAddress();
            if (a == lastAddress) return;
            lastAddress = a;
            count++;
        }
    }

    /** For -r: prints cache c's accesses and misses per data label. */
    static void printRegions(MIPSprogram code, Cache c) {
        TreeMap<Integer, String> labels = new TreeMap<>();
        for (Object o : code.getLocalSymbolTable().getDataSymbols()) {
            mars.assembler.Symbol sy = (mars.assembler.Symbol) o;
            labels.putIfAbsent(sy.getAddress(), sy.getName());
        }
        for (Object o : Globals.symbolTable.getDataSymbols()) {
            mars.assembler.Symbol sy = (mars.assembler.Symbol) o;
            labels.putIfAbsent(sy.getAddress(), sy.getName());
        }
        TreeMap<String, long[]> sum = new TreeMap<>();
        for (java.util.Map.Entry<Integer, long[]> e : c.byWord.entrySet()) {
            int a = e.getKey();
            String name;
            if (Integer.compareUnsigned(a, 0x7F000000) >= 0) name = "(stack)";
            else {
                java.util.Map.Entry<Integer, String> f = labels.floorEntry(a);
                name = f == null ? "(below data)" : f.getValue();
            }
            long[] t = sum.computeIfAbsent(name, k -> new long[2]);
            t[0] += e.getValue()[0];
            t[1] += e.getValue()[1];
        }
        for (java.util.Map.Entry<String, long[]> e : sum.entrySet())
            System.out.println("region=" + e.getKey() + " accesses=" + e.getValue()[0] + " misses=" + e.getValue()[1]);
    }

    /** Builds the profiler from its flags; exits 2 if it isn't compiled or a flag is bad. */
    static Profiler loadProfiler(List<String> opts) {
        try {
            return (Profiler) Class.forName("ArchProfiler").getConstructor(List.class).newInstance(opts);
        } catch (ClassNotFoundException e) {
            System.err.println("error: the profiler flags need ArchProfiler.class on the classpath. Build it with\n"
                    + "  javac -nowarn -cp Mars4_5.jar -d harness/build harness/ArchProfiler.java harness/MarsCache.java");
        } catch (InvocationTargetException e) {
            System.err.println("error: " + e.getCause().getMessage());   // a bad flag value
        } catch (ReflectiveOperationException e) {
            System.err.println("error: can't construct ArchProfiler: " + e);
        }
        System.exit(2);
        return null;
    }

    public static void main(String[] args) throws Exception {
        System.setProperty("java.awt.headless", "true");
        ArrayList<Cache> caches = new ArrayList<>();
        String asm = null;
        boolean regions = false;
        ArrayList<String> progArgs = new ArrayList<>();
        ArrayList<String> profOpts = new ArrayList<>();    // profiler flags and their values, in order
        int i = 0;
        while (i < args.length) {
            if (args[i].equals("-c")) {
                String[] p = args[i + 1].split(",");
                caches.add(new Cache(Integer.parseInt(p[0]), Integer.parseInt(p[1]), Integer.parseInt(p[2])));
                i += 2;
            } else if (args[i].equals("-r")) {
                regions = true;
                i++;
            } else if (PROFILE_VALUE_FLAGS.contains(args[i])) {
                if (i + 1 >= args.length) {
                    System.err.println("error: " + args[i] + " needs a value");
                    System.exit(2);
                }
                profOpts.add(args[i]);
                profOpts.add(args[i + 1]);
                i += 2;
            } else if (args[i].equals("--prefetch") || args[i].equals("--flush")) {
                profOpts.add(args[i++]);
            } else if (args[i].equals("pa")) {
                for (i++; i < args.length; i++) progArgs.add(args[i]);
            } else {
                asm = args[i++];
            }
        }
        if (asm == null) {
            System.err.println("usage: MarsCache [-c blocks,blockWords,setSize]... file.asm [pa arg...]");
            System.exit(2);
        }
        if (caches.isEmpty()) caches.add(new Cache(8, 4, 1));
        if (regions) caches.get(0).byWord = new HashMap<>();
        Profiler prof = profOpts.isEmpty() ? null : loadProfiler(profOpts);

        Globals.initialize(false);
        MIPSprogram code = new MIPSprogram();
        try {
            File main = new File(asm).getAbsoluteFile();
            ArrayList<String> names = new ArrayList<>();
            names.add(main.getPath());
            ArrayList files = FilenameFinder.getFilenameList(names, FilenameFinder.MATCH_ALL_EXTENSIONS);
            ArrayList progs = code.prepareFilesForAssembly(files, main.getPath(), null);
            code.assemble(progs, true, false);
            RegisterFile.initializeProgramCounter(false);
            new ProgramArgumentList(progArgs).storeProgramArguments();
            InstructionCounter ic = new InstructionCounter();
            Globals.memory.addObserver(ic, Memory.textBaseAddress, Memory.textLimitAddress);
            for (Cache c : caches)
                Globals.memory.addObserver(c, Memory.dataSegmentBaseAddress, Memory.stackBaseAddress);
            if (prof != null) {
                try {
                    prof.attach(code);
                } catch (IllegalArgumentException | IllegalStateException e) {
                    System.err.println("error: " + e.getMessage());
                    System.exit(2);
                }
            }
            code.simulate(-1);
            System.out.flush();
            System.out.println();
            for (Cache c : caches)
                System.out.println("cache=" + c.label() + " accesses=" + c.accesses + " hits=" + c.hits
                        + " misses=" + (c.accesses - c.hits));
            System.out.println("instructions=" + ic.count);
            if (regions) printRegions(code, caches.get(0));
            if (prof != null) System.out.println("profile=" + prof.report());
        } catch (ProcessingException e) {
            System.out.println(e.errors().generateErrorAndWarningReport());
            System.exit(1);
        }
        System.exit(0);
    }
}
