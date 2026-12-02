// Headless Data Cache Simulator for MARS 4.5.
//
// MARS's own Data Cache Simulator (Tools menu) only runs in the GUI. This runs a
// program the way "java -jar Mars4_5.jar nc ..." does and attaches the same
// kind of memory observer the GUI tool attaches, with the same cache model:
//   - counts every load/store the MIPS program makes from 0x10000000 up to the
//     stack base (AbstractMarsToolAndApplication's default range)
//   - set = address / 4 / blockWords % sets, tag = address / 4 / blockWords / sets
//   - search the set in order: valid + same tag = hit; first empty block = miss
//     and fill; set full = miss and replace the least recently used block
// That is mars/tools/CacheSimulator.java's AnyCache with the LRU policy, so the
// numbers match the GUI tool's for the same configuration.
//
// Build (from the repo root):
//   javac -cp Mars4_5.jar -d harness/build harness/MarsCache.java
// Run:
//   java -Djava.awt.headless=true -cp Mars4_5.jar:harness/build MarsCache \
//        [-c blocks,blockWords,setSize]... file.asm [pa arg...]
// Several -c options simulate several caches in one run. Default: 8,4,1
// (the GUI default: direct mapped, 8 blocks of 4 words).
//
// Output: the program's own output, then one line per cache:
//   cache=8x4w/1way accesses=N hits=N misses=N
// and a final line:  instructions=N
// With -r, also one line per data label for the FIRST cache, saying where its
// accesses and misses went (an address belongs to the nearest label at or
// below it; everything from 0x7F000000 up is the stack):
//   region=gscore accesses=N misses=N

import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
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

    /** One cache, same placement and LRU replacement as MARS's AnyCache. */
    static final class Cache implements Observer {
        final int blocks, blockWords, setSize, sets;
        final boolean[] valid;
        final int[] tag;
        final long[] lastUse;
        long accesses, hits;
        HashMap<Integer, long[]> byWord;   // -r: word address -> {accesses, misses}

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
            // MARS uses Java int division on the (signed) address; data addresses
            // are all below 0x80000000, so this is the same as unsigned.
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

    public static void main(String[] args) throws Exception {
        System.setProperty("java.awt.headless", "true");
        ArrayList<Cache> caches = new ArrayList<>();
        String asm = null;
        boolean regions = false;
        ArrayList<String> progArgs = new ArrayList<>();
        int i = 0;
        while (i < args.length) {
            if (args[i].equals("-c")) {
                String[] p = args[i + 1].split(",");
                caches.add(new Cache(Integer.parseInt(p[0]), Integer.parseInt(p[1]), Integer.parseInt(p[2])));
                i += 2;
            } else if (args[i].equals("-r")) {
                regions = true;
                i++;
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
            code.simulate(-1);
            System.out.flush();
            System.out.println();
            for (Cache c : caches)
                System.out.println("cache=" + c.label() + " accesses=" + c.accesses + " hits=" + c.hits
                        + " misses=" + (c.accesses - c.hits));
            System.out.println("instructions=" + ic.count);
            if (regions) printRegions(code, caches.get(0));
        } catch (ProcessingException e) {
            System.out.println(e.errors().generateErrorAndWarningReport());
            System.exit(1);
        }
        System.exit(0);
    }
}
