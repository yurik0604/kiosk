import org.llrp.ltk.generated.enumerations.*;
import org.llrp.ltk.generated.messages.*;
import org.llrp.ltk.generated.parameters.*;
import org.llrp.ltk.net.LLRPConnector;
import org.llrp.ltk.net.LLRPEndpoint;
import org.llrp.ltk.types.*;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;

/**
 * MultiAiSpecProbe — ONE ROSpec containing ONE AISpec PER antenna (each with a
 * Duration stop so the ROSpec cycles through them), to see whether this reader
 * services all antennas when they are separate AISpecs. Tests two ROSpec shapes:
 *   (1) each AISpec Duration-stopped + Periodic ROSpec re-arm  (continuous loop)
 *   (2) each AISpec Duration-stopped + Immediate start          (one sweep)
 */
public final class MultiAiSpecProbe implements LLRPEndpoint {
    private static final int T = 8000;
    private static final long ID = 7200L;
    private final Map<Integer,Integer> byAnt = new ConcurrentHashMap<>();

    public static void main(String[] a) throws Exception {
        String host=a[0]; int port=a.length>=2?Integer.parseInt(a[1]):5084;
        long win=a.length>=3?Long.parseLong(a[2]):5000; int[] ants=a.length>=4?csv(a[3]):new int[]{1,3};
        MultiAiSpecProbe p=new MultiAiSpecProbe();
        System.out.println("=== MultiAiSpecProbe "+host+":"+port+"  ants="+Arrays.toString(ants)+" ===");
        System.out.println("One AISpec PER antenna, Duration stop 300ms each, Periodic ROSpec re-arm.\n");
        LLRPConnector c=new LLRPConnector(p,host,port); c.connect(T);
        try {
            p.del(c); p.byAnt.clear();
            int st=p.add(c, ants, 300, true);
            System.out.println("ADD_ROSPEC status = "+st+(st==0?" (M_Success)":" (FAIL)"));
            if(st==0){
                c.transact(new ENABLE_ROSPEC(){{setROSpecID(new UnsignedInteger(ID));}},T);
                c.transact(new START_ROSPEC(){{setROSpecID(new UnsignedInteger(ID));}},T);
                Thread.sleep(win);
                try{c.transact(new STOP_ROSPEC(){{setROSpecID(new UnsignedInteger(ID));}},T);}catch(Throwable ig){}
                try{c.transact(new DISABLE_ROSPEC(){{setROSpecID(new UnsignedInteger(ID));}},T);}catch(Throwable ig){}
            }
            System.out.println("\n  reads per AntennaID: "+new TreeMap<Integer,Integer>(p.byAnt));
            if(p.byAnt.size()>1) System.out.println("  >>> BOTH antennas reported — one-AISpec-per-antenna WORKS on this reader.");
            else System.out.println("  >>> Still only one antenna. Need a different construct.");
        } finally { p.del(c); try{c.disconnect();}catch(Throwable ig){} }
        System.out.println("\n=== done ===");
    }

    int add(LLRPConnector c, int[] ants, long dwellMs, boolean periodic) throws Exception {
        ROBoundarySpec b=new ROBoundarySpec();
        ROSpecStartTrigger st=new ROSpecStartTrigger();
        if(periodic){
            st.setROSpecStartTriggerType(new ROSpecStartTriggerType(ROSpecStartTriggerType.Periodic));
            PeriodicTriggerValue ptv=new PeriodicTriggerValue();
            ptv.setOffset(new UnsignedInteger(0));
            ptv.setPeriod(new UnsignedInteger(dwellMs*ants.length));
            st.setPeriodicTriggerValue(ptv);
        } else {
            st.setROSpecStartTriggerType(new ROSpecStartTriggerType(ROSpecStartTriggerType.Immediate));
        }
        b.setROSpecStartTrigger(st);
        ROSpecStopTrigger rt=new ROSpecStopTrigger();
        rt.setROSpecStopTriggerType(new ROSpecStopTriggerType(ROSpecStopTriggerType.Null));
        rt.setDurationTriggerValue(new UnsignedInteger(0));
        b.setROSpecStopTrigger(rt);
        ROSpec ro=new ROSpec();
        ro.setROSpecID(new UnsignedInteger(ID)); ro.setPriority(new UnsignedByte(0));
        ro.setCurrentState(new ROSpecState(ROSpecState.Disabled)); ro.setROBoundarySpec(b);
        int specIdx=0;
        for(int ant: ants){
            InventoryParameterSpec ips=new InventoryParameterSpec();
            ips.setInventoryParameterSpecID(new UnsignedShort(1));
            ips.setProtocolID(new AirProtocols(AirProtocols.EPCGlobalClass1Gen2));
            AISpec ai=new AISpec();
            UnsignedShortArray ids=new UnsignedShortArray(); ids.add(new UnsignedShort(ant));
            ai.setAntennaIDs(ids);
            AISpecStopTrigger s=new AISpecStopTrigger();
            s.setAISpecStopTriggerType(new AISpecStopTriggerType(AISpecStopTriggerType.Duration));
            s.setDurationTrigger(new UnsignedInteger(dwellMs));
            ai.setAISpecStopTrigger(s);
            ai.addToInventoryParameterSpecList(ips);
            ro.addToSpecParameterList(ai);
            specIdx++;
        }
        ROReportSpec rep=new ROReportSpec();
        rep.setROReportTrigger(new ROReportTriggerType(ROReportTriggerType.Upon_N_Tags_Or_End_Of_ROSpec));
        rep.setN(new UnsignedShort(1));
        TagReportContentSelector sel=new TagReportContentSelector();
        sel.setEnableROSpecID(new Bit(false)); sel.setEnableSpecIndex(new Bit(false));
        sel.setEnableInventoryParameterSpecID(new Bit(false)); sel.setEnableAntennaID(new Bit(true));
        sel.setEnableChannelIndex(new Bit(false)); sel.setEnablePeakRSSI(new Bit(true));
        sel.setEnableFirstSeenTimestamp(new Bit(false)); sel.setEnableLastSeenTimestamp(new Bit(false));
        sel.setEnableTagSeenCount(new Bit(true)); sel.setEnableAccessSpecID(new Bit(false));
        rep.setTagReportContentSelector(sel);
        ro.setROReportSpec(rep);
        ADD_ROSPEC req=new ADD_ROSPEC(); req.setROSpec(ro);
        LLRPMessage r=c.transact(req,T);
        return (r instanceof ADD_ROSPEC_RESPONSE)?((ADD_ROSPEC_RESPONSE)r).getLLRPStatus().getStatusCode().toInteger():-1;
    }
    void del(LLRPConnector c){ try{DELETE_ROSPEC d=new DELETE_ROSPEC(); d.setROSpecID(new UnsignedInteger(ID)); c.transact(d,T);}catch(Throwable ig){} }
    public void messageReceived(LLRPMessage m){
        if(!(m instanceof RO_ACCESS_REPORT))return;
        RO_ACCESS_REPORT r=(RO_ACCESS_REPORT)m;
        if(r.getTagReportDataList()==null)return;
        for(TagReportData d:r.getTagReportDataList())
            if(d.getAntennaID()!=null&&d.getAntennaID().getAntennaID()!=null)
                byAnt.merge(d.getAntennaID().getAntennaID().toInteger(),1,Integer::sum);
    }
    public void errorOccured(String s){ System.out.println("[LTK] "+s); }
    static int[] csv(String s){ String[] q=s.split(","); int[] o=new int[q.length]; for(int i=0;i<q.length;i++)o[i]=Integer.parseInt(q[i].trim()); return o; }
}
