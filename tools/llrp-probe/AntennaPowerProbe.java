import org.llrp.ltk.generated.enumerations.AISpecStopTriggerType;
import org.llrp.ltk.generated.enumerations.AirProtocols;
import org.llrp.ltk.generated.enumerations.ROSpecStartTriggerType;
import org.llrp.ltk.generated.enumerations.ROSpecState;
import org.llrp.ltk.generated.enumerations.ROSpecStopTriggerType;
import org.llrp.ltk.generated.messages.ADD_ROSPEC;
import org.llrp.ltk.generated.messages.ADD_ROSPEC_RESPONSE;
import org.llrp.ltk.generated.messages.DELETE_ROSPEC;
import org.llrp.ltk.generated.parameters.AISpec;
import org.llrp.ltk.generated.parameters.AISpecStopTrigger;
import org.llrp.ltk.generated.parameters.AntennaConfiguration;
import org.llrp.ltk.generated.parameters.C1G2InventoryCommand;
import org.llrp.ltk.generated.parameters.C1G2SingulationControl;
import org.llrp.ltk.generated.parameters.InventoryParameterSpec;
import org.llrp.ltk.generated.parameters.LLRPStatus;
import org.llrp.ltk.generated.parameters.RFTransmitter;
import org.llrp.ltk.generated.parameters.ROBoundarySpec;
import org.llrp.ltk.generated.parameters.ROSpec;
import org.llrp.ltk.generated.parameters.ROSpecStartTrigger;
import org.llrp.ltk.generated.parameters.ROSpecStopTrigger;
import org.llrp.ltk.net.LLRPConnector;
import org.llrp.ltk.types.Bit;
import org.llrp.ltk.types.LLRPMessage;
import org.llrp.ltk.types.TwoBitField;
import org.llrp.ltk.types.UnsignedByte;
import org.llrp.ltk.types.UnsignedInteger;
import org.llrp.ltk.types.UnsignedShort;
import org.llrp.ltk.types.UnsignedShortArray;

/**
 * AntennaPowerProbe — READ-ONLY diagnostic (adds then deletes ROSpecs; never
 * STARTs inventory). Settles ONE question: which ADD_ROSPEC layout the IDX-4000
 * accepts when per-antenna power and the Gen2 singulation control are combined.
 *
 * The app currently sends BOTH a per-antenna AntennaConfiguration (AntennaID=N,
 * RFTransmitter{power}) AND a separate all-antennas AntennaConfiguration
 * (AntennaID=0, C1G2InventoryCommand{singulation}) in the same
 * InventoryParameterSpec. Live logs show that combination returns
 * M_ParameterError on power, so the app drops power and falls back to the
 * reader's own. This probe isolates the cause by trying, in order:
 *
 *   A) power only, AntennaID=1                      (probe already confirmed OK)
 *   B) singulation only, AntennaID=0
 *   C) power(id 1) + singulation(id 0)  — the app's current combined shape
 *   D) power + singulation folded into ONE AntennaID=1 config
 *   E) power folded onto the AntennaID=0 (all) config + singulation on same
 *
 * Each prints the LLRP status. The winning variant tells us how to lay out the
 * ROSpec so power AND singulation both stick.
 *
 *   java AntennaPowerProbe <host> [port] [powerIndex]
 */
public final class AntennaPowerProbe {

    private static final int TRANSACT_TIMEOUT_MS = 8_000;
    private static final long ROSPEC_ID = 4242L;

    public static void main(String[] args) throws Exception {
        if (args.length < 1) {
            System.out.println("usage: AntennaPowerProbe <host> [port] [powerIndex]");
            return;
        }
        String host = args[0];
        int port = args.length >= 2 ? Integer.parseInt(args[1]) : 5084;
        int powerIndex = args.length >= 3 ? Integer.parseInt(args[2]) : 13;

        System.out.println("=== AntennaPowerProbe -> " + host + ":" + port
                + " (powerIndex=" + powerIndex + ") ===");
        LLRPConnector c = new LLRPConnector(new SilentEndpoint(), host, port);
        c.connect(TRANSACT_TIMEOUT_MS);
        System.out.println("connected.\n");

        try {
            tryVariant(c, "A) power only (AntennaID=1)",
                    wrapConfigs(rfConfig(1, powerIndex), null));
            tryVariant(c, "B) singulation only (AntennaID=0)",
                    wrapConfigs(null, singConfig()));
            tryVariant(c, "C) power(id1) + singulation(id0)  [app's current shape]",
                    wrapConfigs(rfConfig(1, powerIndex), singConfig()));
            tryVariant(c, "D) power + singulation folded into ONE id=1 config",
                    wrapConfigs(foldedConfig(1, powerIndex), null));
            tryVariant(c, "E) power on id=0 (all) + singulation on same id=0",
                    wrapConfigs(foldedConfig(0, powerIndex), null));
        } finally {
            deleteQuiet(c);
            try { c.disconnect(); } catch (Throwable ignore) {}
        }
        System.out.println("\n=== done ===");
        System.out.println("The first variant returning M_Success that includes "
                + "BOTH power and singulation is how the app should lay out the ROSpec.");
    }

    // --- ROSpec builders --------------------------------------------------

    /** Wrap up to two AntennaConfigurations into a one-antenna (id 1) ROSpec. */
    private static ROSpec wrapConfigs(AntennaConfiguration a, AntennaConfiguration b) {
        InventoryParameterSpec ips = new InventoryParameterSpec();
        ips.setInventoryParameterSpecID(new UnsignedShort(1));
        ips.setProtocolID(new AirProtocols(AirProtocols.EPCGlobalClass1Gen2));
        if (a != null) ips.addToAntennaConfigurationList(a);
        if (b != null) ips.addToAntennaConfigurationList(b);
        return wrap(ips);
    }

    /** One AntennaConfiguration carrying BOTH RFTransmitter and singulation. */
    private static AntennaConfiguration foldedConfig(int antennaId, int powerIndex) {
        AntennaConfiguration a = new AntennaConfiguration();
        a.setAntennaID(new UnsignedShort(antennaId));
        a.setRFTransmitter(rfTransmitter(powerIndex));
        a.addToAirProtocolInventoryCommandSettingsList(singCommand());
        return a;
    }

    private static ROSpec wrap(InventoryParameterSpec ips) {
        AISpec ai = new AISpec();
        UnsignedShortArray ids = new UnsignedShortArray();
        ids.add(new UnsignedShort(1));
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

        ROSpec ro = new ROSpec();
        ro.setROSpecID(new UnsignedInteger(ROSPEC_ID));
        ro.setPriority(new UnsignedByte(0));
        ro.setCurrentState(new ROSpecState(ROSpecState.Disabled));
        ro.setROBoundarySpec(boundary);
        ro.addToSpecParameterList(ai);
        return ro;
    }

    private static AntennaConfiguration rfConfig(int antennaId, int powerIndex) {
        AntennaConfiguration a = new AntennaConfiguration();
        a.setAntennaID(new UnsignedShort(antennaId));
        a.setRFTransmitter(rfTransmitter(powerIndex));
        return a;
    }

    private static RFTransmitter rfTransmitter(int powerIndex) {
        RFTransmitter rf = new RFTransmitter();
        rf.setTransmitPower(new UnsignedShort(powerIndex));
        rf.setChannelIndex(new UnsignedShort(0));
        rf.setHopTableID(new UnsignedShort(0));
        return rf;
    }

    private static AntennaConfiguration singConfig() {
        AntennaConfiguration a = new AntennaConfiguration();
        a.setAntennaID(new UnsignedShort(0));
        a.addToAirProtocolInventoryCommandSettingsList(singCommand());
        return a;
    }

    private static C1G2InventoryCommand singCommand() {
        C1G2InventoryCommand cmd = new C1G2InventoryCommand();
        cmd.setTagInventoryStateAware(new Bit(false));
        C1G2SingulationControl sc = new C1G2SingulationControl();
        sc.setSession(new TwoBitField()); // session 0 (all bits clear)
        sc.setTagPopulation(new UnsignedShort(0));
        sc.setTagTransitTime(new UnsignedInteger(0));
        cmd.setC1G2SingulationControl(sc);
        return cmd;
    }

    // --- transaction helpers ---------------------------------------------

    private static void tryVariant(LLRPConnector c, String label, ROSpec ro) {
        deleteQuiet(c);
        System.out.println("---- " + label + " ----");
        try {
            ADD_ROSPEC req = new ADD_ROSPEC();
            req.setROSpec(ro);
            LLRPMessage resp = c.transact(req, TRANSACT_TIMEOUT_MS);
            if (resp instanceof ADD_ROSPEC_RESPONSE) {
                LLRPStatus st = ((ADD_ROSPEC_RESPONSE) resp).getLLRPStatus();
                System.out.println("   status = " + describe(st));
            } else {
                System.out.println("   unexpected response: " + resp);
            }
        } catch (Throwable t) {
            System.out.println("   EXCEPTION: " + t.getClass().getSimpleName() + " " + t.getMessage());
        }
        // small settle delay — rapid ADD/DELETE can stall this embedded reader
        try { Thread.sleep(400); } catch (InterruptedException ignore) {}
        System.out.println();
    }

    private static void deleteQuiet(LLRPConnector c) {
        try {
            DELETE_ROSPEC d = new DELETE_ROSPEC();
            d.setROSpecID(new UnsignedInteger(ROSPEC_ID));
            c.transact(d, TRANSACT_TIMEOUT_MS);
        } catch (Throwable ignore) {}
    }

    private static String describe(LLRPStatus st) {
        if (st == null) return "(null status)";
        StringBuilder sb = new StringBuilder();
        sb.append("code=").append(st.getStatusCode());
        if (st.getErrorDescription() != null
                && st.getErrorDescription().toString().trim().length() > 0) {
            sb.append(" desc=\"").append(st.getErrorDescription()).append("\"");
        }
        if (st.getParameterError() != null) {
            sb.append(" paramErr(type=")
              .append(st.getParameterError().getParameterType() == null ? "?"
                      : st.getParameterError().getParameterType().toInteger())
              .append(", code=").append(st.getParameterError().getErrorCode()).append(")");
            if (st.getParameterError().getFieldError() != null) {
                sb.append(" fieldErr(num=")
                  .append(st.getParameterError().getFieldError().getFieldNum().toInteger())
                  .append(", code=").append(st.getParameterError().getFieldError().getErrorCode())
                  .append(")");
            }
        }
        return sb.toString();
    }

    static final class SilentEndpoint implements org.llrp.ltk.net.LLRPEndpoint {
        public void messageReceived(LLRPMessage m) { }
        public void errorOccured(String s) { System.out.println("[LTK error] " + s); }
    }
}
