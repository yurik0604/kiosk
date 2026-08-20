import org.llrp.ltk.generated.messages.GET_READER_CAPABILITIES;
import org.llrp.ltk.generated.messages.GET_READER_CAPABILITIES_RESPONSE;
import org.llrp.ltk.generated.enumerations.GetReaderCapabilitiesRequestedData;
import org.llrp.ltk.generated.parameters.C1G2LLRPCapabilities;
import org.llrp.ltk.generated.parameters.GeneralDeviceCapabilities;
import org.llrp.ltk.generated.parameters.LLRPCapabilities;
import org.llrp.ltk.net.LLRPConnector;
import org.llrp.ltk.net.LLRPEndpoint;
import org.llrp.ltk.types.LLRPMessage;

/**
 * CapabilitiesProbe — asks the reader what it can do. The decisive field for the
 * post-payment EPC-write question is LLRPCapabilities.MaxNumAccessSpecs:
 *   > 0  => the reader supports standard LLRP AccessSpecs (C1G2 read/write).
 *   == 0 => it does NOT; any tag write must go through a proprietary channel.
 * Also prints C1G2 BlockWrite/BlockErase support.
 *
 *   java CapabilitiesProbe <host> [port]
 */
public final class CapabilitiesProbe implements LLRPEndpoint {

    private static final int TIMEOUT_MS = 8_000;

    public static void main(String[] args) throws Exception {
        if (args.length < 1) {
            System.out.println("usage: CapabilitiesProbe <host> [port]");
            return;
        }
        String host = args[0];
        int port = args.length >= 2 ? Integer.parseInt(args[1]) : 5084;

        System.out.println("=== CapabilitiesProbe -> " + host + ":" + port + " ===");
        LLRPConnector c = new LLRPConnector(new CapabilitiesProbe(), host, port);
        c.connect(TIMEOUT_MS);
        try {
            // Ask specifically for LLRP capabilities (subset 2) — some readers
            // answer targeted requests but return an empty payload for "All".
            GET_READER_CAPABILITIES req = new GET_READER_CAPABILITIES();
            req.setRequestedData(new GetReaderCapabilitiesRequestedData(
                    GetReaderCapabilitiesRequestedData.LLRP_Capabilities));
            LLRPMessage resp = c.transact(req, TIMEOUT_MS);
            System.out.println("--- raw response XML ---");
            try { System.out.println(resp.toXMLString()); } catch (Throwable t) {
                System.out.println("(could not render XML: " + t.getMessage() + ")");
            }
            System.out.println("--- end raw ---\n");
            if (!(resp instanceof GET_READER_CAPABILITIES_RESPONSE)) {
                System.out.println("unexpected response: " + resp);
                return;
            }
            GET_READER_CAPABILITIES_RESPONSE r = (GET_READER_CAPABILITIES_RESPONSE) resp;

            GeneralDeviceCapabilities gen = r.getGeneralDeviceCapabilities();
            if (gen != null) {
                System.out.println("Device: modelName="
                        + (gen.getDeviceManufacturerName() == null ? "?" : gen.getDeviceManufacturerName().toInteger())
                        + " model=" + (gen.getModelName() == null ? "?" : gen.getModelName().toInteger())
                        + " fw=" + (gen.getReaderFirmwareVersion() == null ? "?" : gen.getReaderFirmwareVersion()));
            }

            LLRPCapabilities cap = r.getLLRPCapabilities();
            System.out.println("\n--- LLRPCapabilities ---");
            if (cap == null) {
                System.out.println("   (none reported)");
            } else {
                long maxAccess = cap.getMaxNumAccessSpecs() == null ? -1 : cap.getMaxNumAccessSpecs().toLong();
                long maxOps = cap.getMaxNumOpSpecsPerAccessSpec() == null ? -1 : cap.getMaxNumOpSpecsPerAccessSpec().toLong();
                System.out.println("   MaxNumAccessSpecs         = " + maxAccess);
                System.out.println("   MaxNumOpSpecsPerAccessSpec = " + maxOps);
                System.out.println("   MaxNumROSpecs             = "
                        + (cap.getMaxNumROSpecs() == null ? "?" : cap.getMaxNumROSpecs().toLong()));
                System.out.println("   SupportsClientRequestOpSpec = "
                        + (cap.getSupportsClientRequestOpSpec() == null ? "?" : cap.getSupportsClientRequestOpSpec().toBoolean()));

                System.out.println("\n>>> VERDICT:");
                if (maxAccess > 0) {
                    System.out.println("    MaxNumAccessSpecs = " + maxAccess
                            + "  => the reader SUPPORTS standard LLRP AccessSpecs.");
                    System.out.println("    A post-payment C1G2 EPC write is protocol-feasible; the earlier");
                    System.out.println("    'no OpSpec result' is a ROSpec/AccessSpec binding issue to fix,");
                    System.out.println("    not a hard capability gap.");
                } else if (maxAccess == 0) {
                    System.out.println("    MaxNumAccessSpecs = 0  => the reader does NOT support standard");
                    System.out.println("    LLRP AccessSpecs. It accepts ADD_ACCESSSPEC but never executes");
                    System.out.println("    OpSpecs. A tag write is NOT possible via standard LLRP on this");
                    System.out.println("    firmware — it would require Sensormatic's proprietary channel.");
                } else {
                    System.out.println("    MaxNumAccessSpecs not reported — inconclusive.");
                }
            }

            Object apc = r.getAirProtocolLLRPCapabilities();
            if (apc instanceof C1G2LLRPCapabilities) {
                C1G2LLRPCapabilities g = (C1G2LLRPCapabilities) apc;
                System.out.println("\n--- C1G2LLRPCapabilities ---");
                System.out.println("   CanSupportBlockWrite = "
                        + (g.getCanSupportBlockWrite() == null ? "?" : g.getCanSupportBlockWrite().toBoolean()));
                System.out.println("   CanSupportBlockErase = "
                        + (g.getCanSupportBlockErase() == null ? "?" : g.getCanSupportBlockErase().toBoolean()));
            }
        } finally {
            try { c.disconnect(); } catch (Throwable ignore) {}
        }
        System.out.println("\n=== done ===");
    }

    public void messageReceived(LLRPMessage m) { }
    public void errorOccured(String s) { System.out.println("[LTK error] " + s); }
}
