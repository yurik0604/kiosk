import org.llrp.ltk.generated.enumerations.AISpecStopTriggerType;
import org.llrp.ltk.generated.enumerations.AccessReportTriggerType;
import org.llrp.ltk.generated.enumerations.AccessSpecState;
import org.llrp.ltk.generated.enumerations.AccessSpecStopTriggerType;
import org.llrp.ltk.generated.enumerations.AirProtocols;
import org.llrp.ltk.generated.enumerations.C1G2DRValue;
import org.llrp.ltk.generated.enumerations.C1G2MValue;
import org.llrp.ltk.generated.enumerations.C1G2TagInventoryStateAwareI;
import org.llrp.ltk.generated.enumerations.ROReportTriggerType;
import org.llrp.ltk.generated.enumerations.ROSpecStartTriggerType;
import org.llrp.ltk.generated.enumerations.ROSpecState;
import org.llrp.ltk.generated.enumerations.ROSpecStopTriggerType;
import org.llrp.ltk.generated.messages.ADD_ACCESSSPEC;
import org.llrp.ltk.generated.messages.ADD_ACCESSSPEC_RESPONSE;
import org.llrp.ltk.generated.messages.ADD_ROSPEC;
import org.llrp.ltk.generated.messages.ADD_ROSPEC_RESPONSE;
import org.llrp.ltk.generated.messages.DELETE_ACCESSSPEC;
import org.llrp.ltk.generated.messages.DELETE_ROSPEC;
import org.llrp.ltk.generated.messages.DISABLE_ROSPEC;
import org.llrp.ltk.generated.messages.ENABLE_ACCESSSPEC;
import org.llrp.ltk.generated.messages.ENABLE_ROSPEC;
import org.llrp.ltk.generated.messages.RO_ACCESS_REPORT;
import org.llrp.ltk.generated.messages.SET_READER_CONFIG;
import org.llrp.ltk.generated.messages.SET_READER_CONFIG_RESPONSE;
import org.llrp.ltk.generated.messages.START_ROSPEC;
import org.llrp.ltk.generated.messages.STOP_ROSPEC;
import org.llrp.ltk.generated.parameters.AISpec;
import org.llrp.ltk.generated.parameters.AISpecStopTrigger;
import org.llrp.ltk.generated.parameters.AntennaConfiguration;
import org.llrp.ltk.generated.parameters.AccessCommand;
import org.llrp.ltk.generated.parameters.AccessReportSpec;
import org.llrp.ltk.generated.parameters.C1G2InventoryCommand;
import org.llrp.ltk.generated.parameters.C1G2SingulationControl;
import org.llrp.ltk.generated.parameters.RFTransmitter;
import org.llrp.ltk.generated.parameters.AccessSpec;
import org.llrp.ltk.generated.parameters.AccessSpecStopTrigger;
import org.llrp.ltk.generated.parameters.C1G2Read;
import org.llrp.ltk.generated.parameters.C1G2ReadOpSpecResult;
import org.llrp.ltk.generated.parameters.C1G2TagSpec;
import org.llrp.ltk.generated.parameters.C1G2TargetTag;
import org.llrp.ltk.generated.parameters.C1G2Write;
import org.llrp.ltk.generated.parameters.C1G2WriteOpSpecResult;
import org.llrp.ltk.generated.parameters.EPCData;
import org.llrp.ltk.generated.parameters.EPC_96;
import org.llrp.ltk.generated.parameters.InventoryParameterSpec;
import org.llrp.ltk.generated.parameters.ROBoundarySpec;
import org.llrp.ltk.generated.parameters.ROReportSpec;
import org.llrp.ltk.generated.parameters.ROSpec;
import org.llrp.ltk.generated.parameters.ROSpecStartTrigger;
import org.llrp.ltk.generated.parameters.ROSpecStopTrigger;
import org.llrp.ltk.generated.parameters.TagReportContentSelector;
import org.llrp.ltk.generated.parameters.TagReportData;
import org.llrp.ltk.net.LLRPConnector;
import org.llrp.ltk.net.LLRPEndpoint;
import org.llrp.ltk.types.Bit;
import org.llrp.ltk.types.BitArray_HEX;
import org.llrp.ltk.types.LLRPMessage;
import org.llrp.ltk.types.TwoBitField;
import org.llrp.ltk.types.UnsignedByte;
import org.llrp.ltk.types.UnsignedInteger;
import org.llrp.ltk.types.UnsignedShort;
import org.llrp.ltk.types.UnsignedShortArray;
import org.llrp.ltk.types.UnsignedShortArray_HEX;
// NOTE: UnsignedShortArray is retained for the inventory AISpec antenna-id list.

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * EpcWriteProbe — one-shot hardware probe answering the ONLY open question
 * before we build a post-payment "mark paid" tag write:
 *
 *   Does THIS Sensormatic reader/firmware honour a standard LLRP C1G2 write
 *   AccessSpec, i.e. can we overwrite a word of the EPC memory bank (bank 01)?
 *
 * It targets the SGTIN header word (0x30xx) of a GS1 SGTIN-96 EPC and, in a
 * real run, would flip it to 0x1111. By DEFAULT this probe is DRY-RUN: it only
 * READS the target word back (C1G2Read OpSpec) and prints it, writing NOTHING,
 * so you can confirm the reader executes AccessSpec OpSpecs at all without
 * mutating any tag. Pass `--write` to actually perform the C1G2Write.
 *
 * EPC bank word layout (bank 01): word0=StoredCRC, word1=StoredPC,
 * word2=first EPC word (the 0x30xx SGTIN header). So default wordPointer=2.
 *
 * IMPORTANT: disconnect the reader in the app first — the IDX-4000 allows only
 * ONE LLRP client.
 *
 *   java EpcWriteProbe <host> [port] [--write] [--epc HEX] [--word N] [--value 0xHHHH]
 *
 *   --write        actually write (default is dry-run read-back only)
 *   --epc HEX      only operate on this exact EPC (default: first tag seen)
 *   --word N       EPC-bank word offset to target (default 2 = SGTIN header)
 *   --value 0xHHHH the 16-bit word to write (default 0x1111)
 */
public final class EpcWriteProbe implements LLRPEndpoint {

    private static final int TRANSACT_TIMEOUT_MS = 8_000;
    private static final long ROSPEC_ID = 8001L;
    private static final long ACCESSSPEC_ID = 8101L;

    // --- config from args ---
    private boolean doWrite = false;
    private String targetEpc = null;    // null => first tag inventoried
    private int wordPointer = 2;        // word2 = first EPC content word (0x30xx)
    private int writeValue = 0x1111;
    private int antenna = 1;            // only antenna 1 is wired on this reader
    private int powerIndex = 13;        // transmit power index (per-antenna)
    private int bank = 1;               // memory bank: 0=Reserved 1=EPC 2=TID 3=User
    private long accessPassword = 0;    // Gen2 access password (0 = none)
    // Match a specific EPC in the AccessSpec target-tag. Off for the dry-run (fire
    // on any tag to test OpSpec execution); forced ON for --write so a real write
    // can only ever hit the intended EPC.
    private boolean matchEpc = false;

    // --- runtime state ---
    private final List<String> inventoried = new CopyOnWriteArrayList<>();
    private volatile Integer lastWriteResult = null;   // C1G2 write OpSpec result code
    private volatile Integer lastWriteWordsWritten = null;
    private volatile Integer lastReadResult = null;     // C1G2 read OpSpec result code
    private volatile String lastReadData = null;        // hex words read back
    private volatile boolean accessPassActive = false;  // true during the AccessSpec pass
    private volatile int dumpCount = 0;                   // how many raw reports dumped

    public static void main(String[] args) throws Exception {
        if (args.length < 1) {
            System.out.println("usage: EpcWriteProbe <host> [port] [--write] "
                    + "[--epc HEX] [--word N] [--value 0xHHHH] "
                    + "[--antenna N] [--power idx]");
            return;
        }
        String host = args[0];
        int port = 5084;
        EpcWriteProbe probe = new EpcWriteProbe();
        for (int i = 1; i < args.length; i++) {
            String a = args[i];
            switch (a) {
                case "--write": probe.doWrite = true; probe.matchEpc = true; break;
                case "--match": probe.matchEpc = true; break;
                case "--epc":   probe.targetEpc = args[++i].toUpperCase(Locale.US); break;
                case "--word":  probe.wordPointer = Integer.parseInt(args[++i]); break;
                case "--value": probe.writeValue = Integer.decode(args[++i]) & 0xFFFF; break;
                case "--antenna": probe.antenna = Integer.parseInt(args[++i]); break;
                case "--power":  probe.powerIndex = Integer.parseInt(args[++i]); break;
                case "--bank":   probe.bank = Integer.parseInt(args[++i]); break;
                case "--pwd":    probe.accessPassword = Long.decode(args[++i]); break;
                default:
                    if (a.matches("\\d+")) port = Integer.parseInt(a);
                    else System.out.println("(ignoring unknown arg: " + a + ")");
            }
        }

        String[] bankNames = {"Reserved", "EPC", "TID", "User"};
        System.out.println("=== EpcWriteProbe -> " + host + ":" + port + " ===");
        System.out.printf("mode=%s  antenna=%d  power=%d  bank=%d(%s) word=%d  value=0x%04X  pwd=0x%08X  epc=%s%n",
                probe.doWrite ? "WRITE" : "DRY-RUN (read-back only)",
                probe.antenna, probe.powerIndex,
                probe.bank, probe.bank >= 0 && probe.bank < 4 ? bankNames[probe.bank] : "?",
                probe.wordPointer, probe.writeValue, probe.accessPassword,
                probe.targetEpc == null ? "<first seen>" : probe.targetEpc);
        System.out.println("Place ONE tag in the field. (Disconnect the app first.)\n");

        LLRPConnector c = new LLRPConnector(probe, host, port);
        c.connect(TRANSACT_TIMEOUT_MS);
        try {
            probe.run(c);
        } finally {
            probe.deleteAccessQuiet(c);
            probe.deleteRoQuiet(c);
            try { c.disconnect(); } catch (Throwable ignore) {}
        }
        System.out.println("\n=== done ===");
    }

    private void run(LLRPConnector c) throws Exception {
        // 1) Plain inventory to discover the target EPC.
        deleteAccessQuiet(c);
        deleteRoQuiet(c);
        addInventoryRoSpec(c);
        enableStart(c);
        Thread.sleep(2000);
        stopDisable(c);

        if (inventoried.isEmpty()) {
            System.out.println(">>> No tags read. Place a tag in the field and retry.");
            return;
        }
        String epc = targetEpc != null ? targetEpc : inventoried.get(0);
        System.out.println("Inventoried " + inventoried.size() + " tag(s). Target EPC = " + epc);
        if (inventoried.size() > 1 && targetEpc == null) {
            System.out.println("   (multiple tags present — pass --epc to be explicit; "
                    + "using first seen)");
        }

        // 1b) Tell the reader to actually REPORT OpSpec results. Many readers
        //     silently drop AccessSpec OpSpec results unless an AccessReportSpec is
        //     installed via SET_READER_CONFIG. End_Of_AccessSpec forces a report the
        //     moment the OpSpec completes — the most likely fix for "accepted but
        //     never executes".
        setAccessReportSpec(c);

        // 2) Build the AccessSpec: match the target EPC, then either READ (dry)
        //    or WRITE the target word. The AccessSpec fires during the next
        //    inventory pass; results come back inside RO_ACCESS_REPORT.
        deleteRoQuiet(c);           // rebuild RO so the AccessSpec has a fresh pass
        addAccessSpec(c, epc);
        c.transact(new ENABLE_ACCESSSPEC() {{ setAccessSpecID(new UnsignedInteger(ACCESSSPEC_ID)); }},
                TRANSACT_TIMEOUT_MS);
        addInventoryRoSpec(c);
        accessPassActive = true; // mark the pass so messageReceived dumps the raw report
        enableStart(c);
        // Longer dwell so the tag is singulated many times with the AccessSpec
        // active — gives the OpSpec ample chances to execute and report.
        Thread.sleep(4000);
        stopDisable(c);

        // 3) Report the OpSpec result.
        System.out.println();
        if (doWrite) {
            if (lastWriteResult == null) {
                System.out.println(">>> NO C1G2WriteOpSpecResult came back.");
                System.out.println("    The reader accepted the AccessSpec but did not report a");
                System.out.println("    write result — likely the tag left the field before the op,");
                System.out.println("    or this firmware does not execute standard write OpSpecs.");
            } else {
                System.out.printf(">>> C1G2 WRITE result code = %d (%s), wordsWritten=%s%n",
                        lastWriteResult, writeResultName(lastWriteResult),
                        String.valueOf(lastWriteWordsWritten));
                if (lastWriteResult == 0) {
                    System.out.println("    SUCCESS — the reader DID honour a standard EPC-bank write.");
                    System.out.println("    Post-payment 'mark paid' via C1G2Write is FEASIBLE.");
                } else {
                    System.out.println("    Non-zero => write rejected (commonly: EPC bank locked,");
                    System.out.println("    wrong access password, or unsupported). See EPC read-back.");
                }
            }
        } else {
            if (lastReadResult == null) {
                System.out.println(">>> NO C1G2ReadOpSpecResult came back.");
                System.out.println("    The reader did not execute the read OpSpec. Either the tag");
                System.out.println("    left the field, or this firmware ignores standard AccessSpecs");
                System.out.println("    entirely (the key thing this probe is checking).");
            } else {
                System.out.printf(">>> C1G2 READ result code = %d (%s)%n",
                        lastReadResult, readResultName(lastReadResult));
                System.out.println("    EPC-bank word " + wordPointer + " currently = 0x" + lastReadData);
                if (lastReadResult == 0) {
                    System.out.println("    The reader EXECUTES AccessSpec OpSpecs. Re-run with --write");
                    System.out.println("    to confirm a real write (destructive — overwrites the EPC).");
                }
            }
        }
    }

    // --- reader config: force OpSpec-result reporting ----------------------

    private void setAccessReportSpec(LLRPConnector c) throws Exception {
        AccessReportSpec ars = new AccessReportSpec();
        // Whenever_ROReport_Is_Generated (0) is the broadly-supported trigger;
        // some restricted firmwares report OpSpec results only under this one.
        ars.setAccessReportTrigger(
                new AccessReportTriggerType(AccessReportTriggerType.Whenever_ROReport_Is_Generated));
        SET_READER_CONFIG cfg = new SET_READER_CONFIG();
        cfg.setResetToFactoryDefault(new Bit(false));
        cfg.setAccessReportSpec(ars);
        LLRPMessage resp = c.transact(cfg, TRANSACT_TIMEOUT_MS);
        if (resp instanceof SET_READER_CONFIG_RESPONSE) {
            int code = ((SET_READER_CONFIG_RESPONSE) resp).getLLRPStatus()
                    .getStatusCode().toInteger();
            System.out.println("SET_READER_CONFIG(AccessReportSpec=End_Of_AccessSpec) "
                    + (code == 0 ? "OK" : "status=" + code));
        } else {
            System.out.println("SET_READER_CONFIG: unexpected response " + resp);
        }
    }

    // --- AccessSpec construction -------------------------------------------

    private void addAccessSpec(LLRPConnector c, String epc) throws Exception {
        // Target tag: EPC bank. A zero-length mask matches ANY tag — for the
        // dry-run probe we deliberately match-all so the OpSpec fires on whatever
        // is singulated. This isolates "does the reader execute OpSpecs at all?"
        // from "does my per-EPC bit-match line up?" (the latter is a later concern
        // once we know writes work). matchEpc=false => match-all.
        // Target-tag match is always against the EPC bank (bank 1) — that's how we
        // identify WHICH tag to act on, independent of which bank we then read/write.
        C1G2TargetTag target = new C1G2TargetTag();
        target.setMB(new TwoBitField(String.valueOf(1)));
        target.setMatch(new Bit(1));
        target.setPointer(new UnsignedShort(32));
        if (matchEpc) {
            // Exact compare against the given EPC (all-ones mask over its length).
            target.setTagMask(new BitArray_HEX(onesHex(epc.length())));
            target.setTagData(new BitArray_HEX(epc));
        } else {
            // Empty mask + data => matches every tag.
            target.setTagMask(new BitArray_HEX(""));
            target.setTagData(new BitArray_HEX(""));
        }
        List<C1G2TargetTag> targets = new ArrayList<C1G2TargetTag>();
        targets.add(target);

        C1G2TagSpec tagSpec = new C1G2TagSpec();
        tagSpec.setC1G2TargetTagList(targets);

        AccessCommand cmd = new AccessCommand();
        cmd.setAirProtocolTagSpec(tagSpec);

        if (doWrite) {
            C1G2Write w = new C1G2Write();
            w.setOpSpecID(new UnsignedShort(1));
            w.setAccessPassword(new UnsignedInteger(accessPassword));
            w.setMB(new TwoBitField(String.valueOf(bank)));
            w.setWordPointer(new UnsignedShort(wordPointer));
            // WriteData is a hex word array; one 16-bit word e.g. "1111".
            w.setWriteData(new UnsignedShortArray_HEX(String.format("%04X", writeValue)));
            cmd.addToAccessCommandOpSpecList(w);
        } else {
            C1G2Read r = new C1G2Read();
            r.setOpSpecID(new UnsignedShort(1));
            r.setAccessPassword(new UnsignedInteger(accessPassword));
            r.setMB(new TwoBitField(String.valueOf(bank)));
            r.setWordPointer(new UnsignedShort(wordPointer));
            r.setWordCount(new UnsignedShort(1));
            cmd.addToAccessCommandOpSpecList(r);
        }

        AccessSpec spec = new AccessSpec();
        spec.setAccessSpecID(new UnsignedInteger(ACCESSSPEC_ID));
        spec.setAntennaID(new UnsignedShort(0)); // 0 = all antennas
        spec.setProtocolID(new AirProtocols(AirProtocols.EPCGlobalClass1Gen2));
        spec.setCurrentState(new AccessSpecState(AccessSpecState.Disabled));
        spec.setROSpecID(new UnsignedInteger(0)); // 0 = applies to any ROSpec
        AccessSpecStopTrigger stop = new AccessSpecStopTrigger();
        stop.setAccessSpecStopTrigger(
                new AccessSpecStopTriggerType(AccessSpecStopTriggerType.Operation_Count));
        stop.setOperationCountValue(new UnsignedShort(1)); // fire once
        spec.setAccessSpecStopTrigger(stop);
        spec.setAccessCommand(cmd);

        ADD_ACCESSSPEC req = new ADD_ACCESSSPEC();
        req.setAccessSpec(spec);
        LLRPMessage resp = c.transact(req, TRANSACT_TIMEOUT_MS);
        int code = -1;
        if (resp instanceof ADD_ACCESSSPEC_RESPONSE) {
            code = ((ADD_ACCESSSPEC_RESPONSE) resp).getLLRPStatus().getStatusCode().toInteger();
        }
        if (code != 0) {
            System.out.println(">>> ADD_ACCESSSPEC not M_Success (code=" + code + ").");
            System.out.println("    A non-zero/refused code here is the strongest signal that this");
            System.out.println("    reader/firmware does NOT support standard write AccessSpecs.");
        } else {
            System.out.println("ADD_ACCESSSPEC accepted (M_Success).");
        }
    }

    // --- inventory ROSpec (same shape as the other probes) -----------------

    private void addInventoryRoSpec(LLRPConnector c) throws Exception {
        InventoryParameterSpec ips = new InventoryParameterSpec();
        ips.setInventoryParameterSpecID(new UnsignedShort(1));
        ips.setProtocolID(new AirProtocols(AirProtocols.EPCGlobalClass1Gen2));
        // Per-antenna power + singulation folded into ONE config on the target
        // antenna — the only ROSpec shape the IDX-4000 accepts (variant D). Without
        // an explicit RFTransmitter the reader energises nothing and reads 0 tags.
        AntennaConfiguration antCfg = new AntennaConfiguration();
        antCfg.setAntennaID(new UnsignedShort(antenna));
        RFTransmitter rf = new RFTransmitter();
        rf.setTransmitPower(new UnsignedShort(powerIndex));
        rf.setChannelIndex(new UnsignedShort(0)); // must be 0 for this reader
        rf.setHopTableID(new UnsignedShort(0));    // must be 0 for this reader
        antCfg.setRFTransmitter(rf);
        C1G2InventoryCommand inv = new C1G2InventoryCommand();
        inv.setTagInventoryStateAware(new Bit(false));
        C1G2SingulationControl sc = new C1G2SingulationControl();
        sc.setSession(new TwoBitField());          // session 0
        sc.setTagPopulation(new UnsignedShort(0));
        sc.setTagTransitTime(new UnsignedInteger(0));
        inv.setC1G2SingulationControl(sc);
        antCfg.addToAirProtocolInventoryCommandSettingsList(inv);
        ips.addToAntennaConfigurationList(antCfg);

        AISpec ai = new AISpec();
        UnsignedShortArray ids = new UnsignedShortArray();
        ids.add(new UnsignedShort(antenna)); // target the wired antenna only
        ai.setAntennaIDs(ids);
        AISpecStopTrigger stop = new AISpecStopTrigger();
        stop.setAISpecStopTriggerType(new AISpecStopTriggerType(AISpecStopTriggerType.Null));
        stop.setDurationTrigger(new UnsignedInteger(0));
        ai.setAISpecStopTrigger(stop);
        ai.addToInventoryParameterSpecList(ips);

        ROBoundarySpec boundary = new ROBoundarySpec();
        ROSpecStartTrigger start = new ROSpecStartTrigger();
        start.setROSpecStartTriggerType(new ROSpecStartTriggerType(ROSpecStartTriggerType.Immediate));
        boundary.setROSpecStartTrigger(start);
        ROSpecStopTrigger rstop = new ROSpecStopTrigger();
        rstop.setROSpecStopTriggerType(new ROSpecStopTriggerType(ROSpecStopTriggerType.Null));
        rstop.setDurationTriggerValue(new UnsignedInteger(0));
        boundary.setROSpecStopTrigger(rstop);

        ROReportSpec report = new ROReportSpec();
        // Report each tag as it's read so AccessSpec OpSpec results flow back promptly.
        report.setROReportTrigger(new ROReportTriggerType(ROReportTriggerType.Upon_N_Tags_Or_End_Of_ROSpec));
        report.setN(new UnsignedShort(1));
        TagReportContentSelector sel = new TagReportContentSelector();
        sel.setEnableROSpecID(new Bit(false));
        sel.setEnableSpecIndex(new Bit(false));
        sel.setEnableInventoryParameterSpecID(new Bit(false));
        sel.setEnableAntennaID(new Bit(false));
        sel.setEnableChannelIndex(new Bit(false));
        sel.setEnablePeakRSSI(new Bit(false));
        sel.setEnableFirstSeenTimestamp(new Bit(false));
        sel.setEnableLastSeenTimestamp(new Bit(false));
        sel.setEnableTagSeenCount(new Bit(false));
        sel.setEnableAccessSpecID(new Bit(true)); // include AccessSpec id => OpSpec results
        report.setTagReportContentSelector(sel);

        ROSpec ro = new ROSpec();
        ro.setROSpecID(new UnsignedInteger(ROSPEC_ID));
        ro.setPriority(new UnsignedByte(0));
        ro.setCurrentState(new ROSpecState(ROSpecState.Disabled));
        ro.setROBoundarySpec(boundary);
        ro.addToSpecParameterList(ai);
        ro.setROReportSpec(report);

        ADD_ROSPEC req = new ADD_ROSPEC();
        req.setROSpec(ro);
        LLRPMessage resp = c.transact(req, TRANSACT_TIMEOUT_MS);
        if (resp instanceof ADD_ROSPEC_RESPONSE) {
            int code = ((ADD_ROSPEC_RESPONSE) resp).getLLRPStatus().getStatusCode().toInteger();
            if (code != 0) System.out.println("   ADD_ROSPEC not M_Success (code=" + code + ")");
        }
    }

    private void enableStart(LLRPConnector c) throws Exception {
        c.transact(new ENABLE_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS);
        c.transact(new START_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS);
    }

    private void stopDisable(LLRPConnector c) {
        try { c.transact(new STOP_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS); } catch (Throwable ignore) {}
        try { c.transact(new DISABLE_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS); } catch (Throwable ignore) {}
    }

    private void deleteRoQuiet(LLRPConnector c) {
        try {
            DELETE_ROSPEC d = new DELETE_ROSPEC();
            d.setROSpecID(new UnsignedInteger(ROSPEC_ID));
            c.transact(d, TRANSACT_TIMEOUT_MS);
        } catch (Throwable ignore) {}
    }

    private void deleteAccessQuiet(LLRPConnector c) {
        try {
            DELETE_ACCESSSPEC d = new DELETE_ACCESSSPEC();
            d.setAccessSpecID(new UnsignedInteger(ACCESSSPEC_ID));
            c.transact(d, TRANSACT_TIMEOUT_MS);
        } catch (Throwable ignore) {}
    }

    // --- LLRPEndpoint ------------------------------------------------------

    public void messageReceived(LLRPMessage message) {
        if (!(message instanceof RO_ACCESS_REPORT)) return;
        RO_ACCESS_REPORT rep = (RO_ACCESS_REPORT) message;
        if (accessPassActive && dumpCount < 6) {
            // Dump the first few reports during the AccessSpec pass so we can see
            // whether the reader attaches ANY OpSpec result / error to the tag data.
            dumpCount++;
            try {
                System.out.println("--- raw RO_ACCESS_REPORT #" + dumpCount + " (AccessSpec pass) ---");
                System.out.println(rep.toXMLString());
                System.out.println("--- end raw ---");
            } catch (Throwable ignore) {}
        }
        if (rep.getTagReportDataList() == null) return;
        for (TagReportData d : rep.getTagReportDataList()) {
            String epc = epcOf(d);
            if (epc != null && !inventoried.contains(epc)) inventoried.add(epc);
            if (d.getAccessCommandOpSpecResultList() == null) continue;
            for (Object res : d.getAccessCommandOpSpecResultList()) {
                if (res instanceof C1G2WriteOpSpecResult) {
                    C1G2WriteOpSpecResult w = (C1G2WriteOpSpecResult) res;
                    lastWriteResult = w.getResult().intValue();
                    if (w.getNumWordsWritten() != null) {
                        lastWriteWordsWritten = w.getNumWordsWritten().toInteger();
                    }
                } else if (res instanceof C1G2ReadOpSpecResult) {
                    C1G2ReadOpSpecResult r = (C1G2ReadOpSpecResult) res;
                    lastReadResult = r.getResult().intValue();
                    if (r.getReadData() != null) {
                        lastReadData = r.getReadData().toString().toUpperCase(Locale.US);
                    }
                }
            }
        }
    }

    public void errorOccured(String s) { System.out.println("[LTK error] " + s); }

    // --- helpers -----------------------------------------------------------

    private static String epcOf(TagReportData d) {
        if (d.getEPCParameter() == null) return null;
        Object p = d.getEPCParameter();
        if (p instanceof EPC_96) return ((EPC_96) p).getEPC().toString().toUpperCase(Locale.US);
        if (p instanceof EPCData) return ((EPCData) p).getEPC().toString().toUpperCase(Locale.US);
        return p.toString().toUpperCase(Locale.US);
    }

    /** All-ones hex string of the same nibble length as the given EPC — an exact
     *  compare mask for {@link BitArray_HEX}. */
    private static String onesHex(int nibbleLen) {
        StringBuilder sb = new StringBuilder(nibbleLen);
        for (int i = 0; i < nibbleLen; i++) sb.append('F');
        return sb.toString();
    }

    // C1G2 write/read result codes (LLRP spec, C1G2WriteOpSpecResult.Result):
    // 0 Success, 1 tag-mem-overrun, 2 tag-mem-locked, 3 insufficient-power,
    // 4 nonspecific-tag-error, 5 no-response, 6 nonspecific-reader-error.
    private static String writeResultName(int code) {
        switch (code) {
            case 0: return "Success";
            case 1: return "Tag memory overrun";
            case 2: return "Tag memory locked";
            case 3: return "Insufficient power";
            case 4: return "Nonspecific tag error";
            case 5: return "No response from tag";
            case 6: return "Nonspecific reader error";
            default: return "code " + code;
        }
    }

    private static String readResultName(int code) {
        switch (code) {
            case 0: return "Success";
            case 1: return "Nonspecific tag error";
            case 2: return "No response from tag";
            case 3: return "Nonspecific reader error";
            default: return "code " + code;
        }
    }

    // Referenced only to keep imports meaningful across LTK versions; harmless.
    @SuppressWarnings("unused")
    private static final Object[] KEEP = {
        C1G2MValue.class, C1G2DRValue.class, C1G2TagInventoryStateAwareI.class,
        AccessReportTriggerType.class,
    };
}
