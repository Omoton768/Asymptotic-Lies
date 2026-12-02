// Scripted, headless run of the interactive demo, with screenshots.
//
// Plays the part of the Keyboard and Display MMIO Simulator (types keys into
// 0xFFFF0004 and sets the ready bit; clears it when the program reads the key,
// as the real tool does) and of the Bitmap Display (saves the 512x512 frame
// buffer at 0x10010000 as a PNG). Everything else is MARS running demo.asm.
//
// Build:  javac -cp Mars4_5.jar -d harness/build harness/DemoDriver.java
// Run (from the repo root, so S / W / CUSTOM find their files):
//   java -Djava.awt.headless=true -cp Mars4_5.jar:harness/build DemoDriver \
//        src/demo.asm OUTDIR  STEP...
// Steps, in order:
//   k:CHARS     type each character: wait until the demo reads it, then run
//               200k more instructions so it acts on it; "k:_" = space
//   run:N       run N more instructions
//   until:ADDR=VAL[,N]  run until the word at ADDR (hex, or a label from
//               "labels" below) equals VAL, checking every 100k instructions,
//               at most N instructions (default 200M)
//   untilnot:ADDR=VAL[,N]  the same, until the word is NOT VAL
//   shot:NAME   save OUTDIR/NAME.png
//   peek:LABEL  print the word at a data label (gm_on, srch_status, ...)
//   words:LABEL,N  print N words starting at a label, space-separated
// Labels are looked up in the assembled program's symbol table.
// With "-" as the only step, steps are read from stdin one per line, and
// every step's output ends with a line "#END" (harness/test_game.py drives
// the game this way, deciding each step from the last one's answer).

import java.awt.image.BufferedImage;
import java.io.BufferedReader;
import java.io.File;
import java.io.InputStreamReader;
import java.util.ArrayList;
import java.util.Observable;
import java.util.Observer;

import javax.imageio.ImageIO;

import mars.Globals;
import mars.MIPSprogram;
import mars.ProcessingException;
import mars.mips.hardware.AccessNotice;
import mars.mips.hardware.Memory;
import mars.mips.hardware.MemoryAccessNotice;
import mars.mips.hardware.RegisterFile;
import mars.simulator.ProgramArgumentList;
import mars.util.FilenameFinder;

public class DemoDriver {
    static final int RX_CTRL = 0xFFFF0000, RX_DATA = 0xFFFF0004, FB = 0x10010000, W = 512, H = 512;
    static MIPSprogram code;
    static boolean exited = false;
    static long executed = 0;

    static int addr(String s) {
        if (s.startsWith("0x")) return (int) Long.parseLong(s.substring(2), 16);
        int a = Globals.symbolTable.getAddressLocalOrGlobal(s);
        if (a == -1) a = code.getLocalSymbolTable().getAddressLocalOrGlobal(s);
        if (a == -1) throw new IllegalArgumentException("no such label: " + s);
        return a;
    }

    static int peek(int a) throws Exception { return Globals.memory.getWordNoNotify(a); }

    static void run(long n) throws ProcessingException {
        if (exited) return;
        while (n > 0) {
            int chunk = (int) Math.min(n, 50_000_000L);
            boolean done = code.simulate(chunk);
            executed += chunk;
            n -= chunk;
            if (done) { exited = true; System.out.println("  (program exited)"); return; }
        }
    }

    static void type(char c) throws Exception {
        synchronized (Globals.memoryAndRegistersLock) {
            Globals.memory.setRawWord(RX_DATA, c);
            Globals.memory.setRawWord(RX_CTRL, Globals.memory.getRawWord(RX_CTRL) | 1);
        }
        // Wait until the program has read the key (Ready cleared), then let the
        // frame loop act on it. A full redraw takes ~1M instructions with no
        // key reads, so typing on a fixed schedule would overwrite keys.
        long spent = 0;
        while ((Globals.memory.getRawWord(RX_CTRL) & 1) != 0 && !exited && spent < 100_000_000L) {
            run(20_000);
            spent += 20_000;
        }
        // The demo moves the key into its queue (in_kq) while it waits out a
        // frame, and handles the queue at the start of the next frame (30 ms of
        // wall-clock time later), so also wait for that queue to drain.
        int head = addr("in_kq_head"), tail = addr("in_kq_tail");
        while (peek(head) != peek(tail) && !exited && spent < 100_000_000L) {
            run(20_000);
            spent += 20_000;
        }
        run(200_000);
    }

    static void shot(File f) throws Exception {
        BufferedImage img = new BufferedImage(W, H, BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++)
                img.setRGB(x, y, Globals.memory.getWordNoNotify(FB + 4 * (y * W + x)) & 0xFFFFFF);
        ImageIO.write(img, "png", f);
        System.out.println("  saved " + f.getPath());
    }

    static void step(String s, File out) throws Exception {
        System.out.println(s);
        if (s.startsWith("k:")) {
            for (char c : s.substring(2).toCharArray()) type(c == '_' ? ' ' : c);
        } else if (s.startsWith("run:")) {
            run(Long.parseLong(s.substring(4)));
        } else if (s.startsWith("until:") || s.startsWith("untilnot:")) {
            boolean not = s.startsWith("untilnot:");
            String[] p = s.substring(not ? 9 : 6).split("[=,]");
            int a = addr(p[0]), v = Integer.parseInt(p[1]);
            long max = p.length > 2 ? Long.parseLong(p[2]) : 200_000_000L, spent = 0;
            while (((peek(a) == v) == not) && spent < max && !exited) { run(100_000); spent += 100_000; }
            boolean ok = (peek(a) == v) != not;
            System.out.println("  " + p[0] + "=" + peek(a) + " after " + spent + " instructions"
                    + (ok ? "" : "  ** TIMED OUT **"));
        } else if (s.startsWith("shot:")) {
            shot(new File(out, s.substring(5) + ".png"));
        } else if (s.startsWith("peek:")) {
            for (String l : s.substring(5).split(","))
                System.out.println("  " + l + " = " + peek(addr(l)));
        } else if (s.startsWith("words:")) {
            String[] p = s.substring(6).split(",");
            int a = addr(p[0]), n = Integer.parseInt(p[1]);
            StringBuilder b = new StringBuilder("  " + p[0] + " =");
            for (int i = 0; i < n; i++) b.append(' ').append(peek(a + 4 * i));
            System.out.println(b);
        } else {
            throw new IllegalArgumentException("unknown step: " + s);
        }
        if (exited) System.out.println("  (exited)");
    }

    public static void main(String[] args) throws Exception {
        System.setProperty("java.awt.headless", "true");
        String asm = args[0];
        File out = new File(args[1]);
        out.mkdirs();
        Globals.initialize(false);
        code = new MIPSprogram();
        File main = new File(asm).getAbsoluteFile();
        ArrayList<String> names = new ArrayList<>();
        names.add(main.getPath());
        try {
            code.assemble(code.prepareFilesForAssembly(
                    FilenameFinder.getFilenameList(names, FilenameFinder.MATCH_ALL_EXTENSIONS), main.getPath(), null),
                    true, false);
        } catch (ProcessingException e) {
            System.out.println(e.errors().generateErrorAndWarningReport());
            System.exit(1);
        }
        RegisterFile.initializeProgramCounter(false);
        new ProgramArgumentList(new ArrayList<String>()).storeProgramArguments();
        // the keyboard tool's job: a MIPS read of the data register clears Ready
        Globals.memory.addObserver(new Observer() {
            public void update(Observable o, Object arg) {
                MemoryAccessNotice n = (MemoryAccessNotice) arg;
                if (n.accessIsFromMIPS() && n.getAccessType() == AccessNotice.READ && n.getAddress() == RX_DATA) {
                    try { Globals.memory.setRawWord(RX_CTRL, Globals.memory.getRawWord(RX_CTRL) & ~1); }
                    catch (Exception e) { throw new RuntimeException(e); }
                }
            }
        }, RX_DATA, RX_DATA);

        try {
            if (args.length == 3 && args[2].equals("-")) {
                BufferedReader in = new BufferedReader(new InputStreamReader(System.in));
                String line;
                while ((line = in.readLine()) != null) {
                    line = line.trim();
                    if (!line.isEmpty()) step(line, out);
                    System.out.println("#END");
                    System.out.flush();
                }
            } else {
                for (int i = 2; i < args.length; i++) step(args[i], out);
            }
        } catch (ProcessingException e) {
            System.out.println("RUNTIME ERROR after ~" + executed + " instructions:\n"
                    + e.errors().generateErrorAndWarningReport());
            System.out.println("#END");
            System.exit(1);
        }
        System.out.println("done, ~" + executed + " instructions");
        System.exit(0);
    }
}
