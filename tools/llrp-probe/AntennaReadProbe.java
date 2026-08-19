import org.llrp.ltk.generated.enumerations.AISpecStopTriggerType;
import org.llrp.ltk.generated.enumerations.AirProtocols;
import org.llrp.ltk.generated.enumerations.ROReportTriggerType;
import org.llrp.ltk.generated.enumerations.ROSpecStartTriggerType;
import org.llrp.ltk.generated.enumerations.ROSpecState;
import org.llrp.ltk.generated.enumerations.ROSpecStopTriggerType;
import org.llrp.ltk.generated.messages.ADD_ROSPEC;
import org.llrp.ltk.generated.messages.ADD_ROSPEC_RESPONSE;
import org.llrp.ltk.generated.messages.DELETE_ROSPEC;
import org.llrp.ltk.generated.messages.DISABLE_ROSPEC;
import org.llrp.ltk.generated.messages.ENABLE_ROSPEC;
import org.llrp.ltk.generated.messages.RO_ACCESS_REPORT;
import org.llrp.ltk.generated.messages.START_ROSPEC;
import org.llrp.ltk.generated.messages.STOP_ROSPEC;
import org.llrp.ltk.generated.parameters.AISpec;
import org.llrp.ltk.generated.parameters.AISpecStopTrigger;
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
import org.llrp.ltk.types.LLRPMessage;
import org.llrp.ltk.types.UnsignedByte;
import org.llrp.ltk.types.UnsignedInteger;
import org.llrp.ltk.types.UnsignedShort;
import org.llrp.ltk.types.UnsignedShortArray;

import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.ConcurrentHashMap;

/**
 * AntennaReadProbe — inventories ONE antenna at a time and counts how many
 * distinct tags each antenna sees, plus a per-antenna reported-count. Answers:
 * "does antenna 4 physically read tags when told to, independent of the app?"
 *
 * For each antenna in the list it: ADD_ROSPEC (single antenna, N=1 report),
 * ENABLE+START, collects RO_ACCESS_REPORTs for [windowMs], STOP+DISABLE+DELETE.
 * It briefly runs inventory (so put tags in front of each antenna), but changes
 * no persistent reader config.
 *
 *   java AntennaReadProbe <host> [port] [windowMs] [antennas csv, default 1,2,3,4]
 */
public final class AntennaReadProbe implements LLRPEndpoint {

    private static final int TRANSACT_TIMEOUT_MS = 8_000;
    private static final long ROSPEC_ID = 7001L;

    /** epc -> count, for the antenna currently being measured. */
    private final Map<String, Integer> seen = new ConcurrentHashMap<>();
    /** antennaID reported in each tag -> count (sanity: should match the probed one). */
    private final Map<Integer, Integer> reportedAntenna = new ConcurrentHashMap<>();

    public static void main(String[] args) throws Exception {
        if (args.length < 1) {
            System.out.println("usage: AntennaReadProbe <host> [port] [windowMs] [antennasCsv]");
            return;
        }
        String host = args[0];
        int port = args.length >= 2 ? Integer.parseInt(args[1]) : 5084;
        long windowMs = args.length >= 3 ? Long.parseLong(args[2]) : 2500L;
        int[] antennas = args.length >= 4 ? parseCsv(args[3]) : new int[] {1, 2, 3, 4};

        AntennaReadProbe probe = new AntennaReadProbe();
        System.out.println("=== AntennaReadProbe -> " + host + ":" + port
                + "  window=" + windowMs + "ms ===");
        System.out.println("Put tags in front of EACH antenna as it is probed.\n");

        LLRPConnector c = new LLRPConnector(probe, host, port);
        c.connect(TRANSACT_TIMEOUT_MS);
        try {
            for (int ant : antennas) {
                probe.measure(c, ant, windowMs);
            }
        } finally {
            probe.deleteQuiet(c);
            try { c.disconnect(); } catch (Throwable ignore) {}
        }
        System.out.println("\n=== done ===");
        System.out.println("An antenna that reads 0 tags with tags in front of it "
                + "is not energising (wiring/port/reader issue), not an app bug.");
    }

    private void measure(LLRPConnector c, int antennaId, long windowMs) throws Exception {
        deleteQuiet(c);
        seen.clear();
        reportedAntenna.clear();

        int status = addSingleAntenna(c, antennaId);
        System.out.println("---- antenna " + antennaId + " ----");
        if (status != 0) {
            System.out.println("   ADD_ROSPEC not M_Success (code=" + status + ") — skipping");
            System.out.println();
            return;
        }
        c.transact(new ENABLE_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS);
        c.transact(new START_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS);

        Thread.sleep(windowMs);

        try { c.transact(new STOP_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS); } catch (Throwable ignore) {}
        try { c.transact(new DISABLE_ROSPEC() {{ setROSpecID(new UnsignedInteger(ROSPEC_ID)); }}, TRANSACT_TIMEOUT_MS); } catch (Throwable ignore) {}

        int distinct = seen.size();
        int totalReads = 0;
        for (int v : seen.values()) totalReads += v;
        System.out.println("   distinct tags = " + distinct + "   total reads = " + totalReads);
        if (!reportedAntenna.isEmpty()) {
            System.out.println("   reported AntennaID(s) in tags: " + new TreeMap<Integer, Integer>(reportedAntenna));
        }
        if (distinct == 0) {
            System.out.println("   >>> NO reads on antenna " + antennaId
                    + " (check tag placement / port cabling / reader port enable)");
        }
        System.out.println();
    }

    private int addSingleAntenna(LLRPConnector c, int antennaId) throws Exception {
        InventoryParameterSpec ips = new InventoryParameterSpec();
        ips.setInventoryParameterSpecID(new UnsignedShort(1));
        ips.setProtocolID(new AirProtocols(AirProtocols.EPCGlobalClass1Gen2));

        AISpec ai = new AISpec();
        UnsignedShortArray ids = new UnsignedShortArray();
        ids.add(new UnsignedShort(antennaId));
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
        report.setROReportTrigger(new ROReportTriggerType(ROReportTriggerType.Upon_N_Tags_Or_End_Of_ROSpec));
        report.setN(new UnsignedShort(1));
        TagReportContentSelector sel = new TagReportContentSelector();
        sel.setEnableROSpecID(new Bit(false));
        sel.setEnableSpecIndex(new Bit(false));
        sel.setEnableInventoryParameterSpecID(new Bit(false));
        sel.setEnableAntennaID(new Bit(true));
        sel.setEnableChannelIndex(new Bit(false));
        sel.setEnablePeakRSSI(new Bit(true));
        sel.setEnableFirstSeenTimestamp(new Bit(false));
        sel.setEnableLastSeenTimestamp(new Bit(false));
        sel.setEnableTagSeenCount(new Bit(true));
        sel.setEnableAccessSpecID(new Bit(false));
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
            return ((ADD_ROSPEC_RESPONSE) resp).getLLRPStatus().getStatusCode().toInteger();
        }
        return -1;
    }

    private void deleteQuiet(LLRPConnector c) {
        try {
            DELETE_ROSPEC d = new DELETE_ROSPEC();
            d.setROSpecID(new UnsignedInteger(ROSPEC_ID));
            c.transact(d, TRANSACT_TIMEOUT_MS);
        } catch (Throwable ignore) {}
    }

    // --- LLRPEndpoint ------------------------------------------------------

    public void messageReceived(LLRPMessage message) {
        if (!(message instanceof RO_ACCESS_REPORT)) return;
        RO_ACCESS_REPORT rep = (RO_ACCESS_REPORT) message;
        if (rep.getTagReportDataList() == null) return;
        for (TagReportData d : rep.getTagReportDataList()) {
            String epc = epcOf(d);
            if (epc == null) continue;
            seen.merge(epc, 1, Integer::sum);
            if (d.getAntennaID() != null && d.getAntennaID().getAntennaID() != null) {
                int a = d.getAntennaID().getAntennaID().toInteger();
                reportedAntenna.merge(a, 1, Integer::sum);
            }
        }
    }

    public void errorOccured(String s) { System.out.println("[LTK error] " + s); }

    private static String epcOf(TagReportData d) {
        if (d.getEPCParameter() == null) return null;
        Object p = d.getEPCParameter();
        if (p instanceof EPC_96) return ((EPC_96) p).getEPC().toString().toUpperCase(Locale.US);
        if (p instanceof EPCData) return ((EPCData) p).getEPC().toString().toUpperCase(Locale.US);
        return p.toString().toUpperCase(Locale.US);
    }

    private static int[] parseCsv(String csv) {
        String[] parts = csv.split(",");
        int[] out = new int[parts.length];
        for (int i = 0; i < parts.length; i++) out[i] = Integer.parseInt(parts[i].trim());
        return out;
    }
}
