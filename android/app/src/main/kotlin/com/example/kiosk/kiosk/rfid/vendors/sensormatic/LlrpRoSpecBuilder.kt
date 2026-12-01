package com.example.kiosk.kiosk.rfid.vendors.sensormatic

import org.llrp.ltk.generated.enumerations.AISpecStopTriggerType
import org.llrp.ltk.generated.enumerations.AirProtocols
import org.llrp.ltk.generated.enumerations.ROReportTriggerType
import org.llrp.ltk.generated.enumerations.ROSpecStartTriggerType
import org.llrp.ltk.generated.enumerations.ROSpecState
import org.llrp.ltk.generated.enumerations.ROSpecStopTriggerType
import org.llrp.ltk.generated.enumerations.C1G2StateUnawareAction
import org.llrp.ltk.generated.messages.SET_READER_CONFIG
import org.llrp.ltk.generated.parameters.AISpec
import org.llrp.ltk.generated.parameters.AISpecStopTrigger
import org.llrp.ltk.generated.parameters.AntennaConfiguration
import org.llrp.ltk.generated.parameters.C1G2Filter
import org.llrp.ltk.generated.parameters.C1G2InventoryCommand
import org.llrp.ltk.generated.parameters.C1G2SingulationControl
import org.llrp.ltk.generated.parameters.C1G2TagInventoryMask
import org.llrp.ltk.generated.parameters.C1G2TagInventoryStateUnawareFilterAction
import org.llrp.ltk.generated.parameters.InventoryParameterSpec
import org.llrp.ltk.generated.parameters.PeriodicTriggerValue
import org.llrp.ltk.generated.parameters.RFTransmitter
import org.llrp.ltk.generated.parameters.ROBoundarySpec
import org.llrp.ltk.generated.parameters.ROReportSpec
import org.llrp.ltk.generated.parameters.ROSpec
import org.llrp.ltk.generated.parameters.ROSpecStartTrigger
import org.llrp.ltk.generated.parameters.ROSpecStopTrigger
import org.llrp.ltk.generated.parameters.TagReportContentSelector
import org.llrp.ltk.types.Bit
import org.llrp.ltk.types.BitArray_HEX
import org.llrp.ltk.types.TwoBitField
import org.llrp.ltk.types.UnsignedInteger
import org.llrp.ltk.types.UnsignedShort
import org.llrp.ltk.types.UnsignedShortArray

/**
 * Builds the inventory ROSpec the kiosk uses:
 *   - ONE AISpec per enabled antenna (see below), each Duration-stopped,
 *   - a Periodic ROSpec start trigger that re-arms the whole antenna sweep so it
 *     loops continuously until STOP_ROSPEC,
 *   - report on every tag (N=1) with RSSI, antenna, channel, timestamp and
 *     seen-count.
 *
 * ## Multi-antenna on the IDX-4000 — one AISpec PER antenna (VERIFIED)
 *
 * The LLRP spec says a single AISpec listing several antennas should inventory
 * them all, but the **IDX-4000 does not** — a live probe (2026-08-03) showed
 * `AntennaIDs=[1,3]` in ONE AISpec reads only antenna 1 (`{1=79}`), while ONE
 * AISpec PER antenna reads both (`{1=8, 3=30}`). So we emit a separate AISpec
 * per antenna and re-arm the sweep with a Periodic start trigger. Each AISpec is
 * Duration-stopped; because a Null-stop multi-AISpec ROSpec would end on
 * AllSpecsDone after one sweep, the Periodic re-arm is what makes it continuous.
 *
 * ## Per-antenna power on the IDX-4000 — VERIFIED
 *
 * Contrary to earlier assumptions, the IDX-4000 **accepts** per-antenna power
 * via AntennaConfiguration → RFTransmitter{ TransmitPower } inside the
 * InventoryParameterSpec (confirmed by live LLRP probe 2026-07-28; see
 * `tools/llrp-probe/README.md`). Two rules make the difference:
 *
 *   1. `ChannelIndex` and `HopTableID` MUST be **0** (reader manages hopping).
 *      Non-zero values are what previously produced M_ParameterError.
 *   2. `TransmitPower` is a table **index**, not dBm. The reader does not report
 *      its TransmitPowerLevelTable, but the empirically valid index range is
 *      0..64 — the caller maps dBm→index and clamps (see LlrpClient).
 *
 * If a given reader/firmware still rejects the AntennaConfiguration, the client
 * retries with [antennaPowers] empty (protocolID only) and warns.
 */
object LlrpRoSpecBuilder {

    /** ChannelIndex/HopTableID = 0 → "reader chooses"; required by the IDX-4000. */
    private const val READER_MANAGED_CHANNEL = 0
    private const val READER_MANAGED_HOP_TABLE = 0

    /**
     * Bit offset of the EPC content within the EPC bank: 32 bits (16-bit StoredCRC
     * + 16-bit StoredPC) precede it. Used as the C1G2TargetTag compare pointer.
     */
    private const val EPC_CONTENT_BIT_OFFSET = 32

    /**
     * Per-antenna dwell (ms) for continuous multi-antenna inventory. Each
     * antenna's AISpec runs for this long before the reader advances to the
     * next; the ROSpec then repeats, so every antenna is visited ~every
     * (dwell × antennaCount) ms. Small enough to feel simultaneous, large enough
     * to singulate the tags in front of each antenna.
     */
    private const val ANTENNA_DWELL_MS = 250L

    /**
     * Headroom (ms) added to the Periodic re-arm period beyond the raw sweep
     * length, so the whole antenna sweep completes before the ROSpec re-arms.
     * Without it the period equals the sweep and the re-arm clips the last
     * antenna's dwell — the reason antenna 1 ran far longer than antenna 2.
     */
    private const val REARM_HEADROOM_MS = 100L

    /**
     * @param antennaPowers ordered (antennaId, powerIndex) pairs. antennaId 0 =
     *   all antennas. Empty ⇒ no per-antenna power.
     * @param epcFilter optional reader-side EPC filter (drops non-matching tags).
     * @param singulation optional Gen2 session/target control. Keeps overlapping
     *   antennas all reporting the same tag (see [SingulationSetting]).
     */
    fun continuousInventory(
        roSpecId: Long,
        antennaMask: Int,
        antennaPowers: List<Pair<Int, Int>>,
        epcFilter: EpcFilterSpec? = null,
        singulation: SingulationSetting? = null,
        reportOpSpecResults: Boolean = false,
    ): ROSpec {
        // One AISpec per antenna — the IDX-4000 does NOT service multiple
        // antennas listed in a single AISpec (verified on hardware: AntennaIDs=
        // [1,3] in one AISpec only ever reads antenna 1; separate AISpecs read
        // both). Each antenna dwells ANTENNA_DWELL_MS, then the reader advances.
        val aiSpecs = buildAiSpecs(antennaMask, antennaPowers, epcFilter, singulation, ANTENNA_DWELL_MS)
        // Each AISpec is Duration-stopped, so after the last one the ROSpec hits
        // AllSpecsDone and ENDS. To read continuously we re-arm the whole sweep
        // with a Periodic start trigger. The period MUST exceed the sweep length,
        // or the re-arm fires while the LAST antenna is mid-dwell and cuts it off
        // — biasing time toward antenna 1 (which always gets a fresh start) and
        // starving the last antenna (observed: antenna 2 read only ~½s). Adding
        // REARM_HEADROOM_MS guarantees the whole sweep completes before the next
        // one begins, so every antenna gets equal airtime.
        val sweepMs = ANTENNA_DWELL_MS * aiSpecs.size.coerceAtLeast(1)
        val periodMs = sweepMs + REARM_HEADROOM_MS
        return ROSpec().apply {
            roSpecID = UnsignedInteger(roSpecId)
            priority = org.llrp.ltk.types.UnsignedByte(0)
            currentState = ROSpecState(ROSpecState.Disabled)
            roBoundarySpec = buildPeriodicBoundary(periodMs)
            aiSpecs.forEach { addToSpecParameterList(it) }
            roReportSpec = buildReportSpec(reportOpSpecResults)
        }
    }

    /**
     * Self-cycling "duty cycle" ROSpec: the reader restarts inventory every
     * (readMs + idleMs) via a Periodic start trigger, and each run stops after
     * readMs via the AISpec duration stop trigger — so the gap between the read
     * window ending and the next periodic restart is the idle window.
     */
    fun periodicInventory(
        roSpecId: Long,
        antennaMask: Int,
        antennaPowers: List<Pair<Int, Int>>,
        readMs: Long,
        idleMs: Long,
        epcFilter: EpcFilterSpec? = null,
        singulation: SingulationSetting? = null,
    ): ROSpec {
        // Period = readMs + idleMs; the antenna sweep runs for ~readMs, so idleMs
        // is the built-in re-arm headroom — the last antenna is never clipped as
        // long as idleMs > 0 (validated upstream). This is why NATIVE mode is
        // balanced across antennas where HOST/continuous needed REARM_HEADROOM_MS.
        val periodMs = readMs + idleMs
        // Split the read window across the enabled antennas so each is visited
        // within one burst; one AISpec per antenna (see continuousInventory —
        // this reader ignores extra antennas listed in a single AISpec).
        val perAntennaMs = perAntennaDwell(antennaMask, readMs)
        val aiSpecs =
            buildAiSpecs(antennaMask, antennaPowers, epcFilter, singulation, perAntennaMs)
        return ROSpec().apply {
            roSpecID = UnsignedInteger(roSpecId)
            priority = org.llrp.ltk.types.UnsignedByte(0)
            currentState = ROSpecState(ROSpecState.Disabled)
            roBoundarySpec = buildPeriodicBoundary(periodMs)
            aiSpecs.forEach { addToSpecParameterList(it) }
            roReportSpec = buildReportSpec(false)
        }
    }

    private fun buildPeriodicBoundary(periodMs: Long): ROBoundarySpec = ROBoundarySpec().apply {
        roSpecStartTrigger = ROSpecStartTrigger().apply {
            roSpecStartTriggerType = ROSpecStartTriggerType(ROSpecStartTriggerType.Periodic)
            periodicTriggerValue = PeriodicTriggerValue().apply {
                offset = UnsignedInteger(0)
                period = UnsignedInteger(periodMs)
            }
        }
        roSpecStopTrigger = ROSpecStopTrigger().apply {
            roSpecStopTriggerType = ROSpecStopTriggerType(ROSpecStopTriggerType.Null)
            durationTriggerValue = UnsignedInteger(0)
        }
    }

    /**
     * One AISpec per enabled antenna so the reader cycles through them all. The
     * IDX-4000 only services the FIRST antenna of a multi-antenna AISpec
     * (verified on hardware), so each antenna needs its own AISpec.
     *
     * Empty mask ⇒ a single all-antennas (id 0) AISpec and let the reader manage
     * its own sweep.
     */
    private fun buildAiSpecs(
        antennaMask: Int,
        antennaPowers: List<Pair<Int, Int>>,
        epcFilter: EpcFilterSpec?,
        singulation: SingulationSetting?,
        durationMs: Long,
    ): List<AISpec> {
        val antennas = expandMask(antennaMask)
        if (antennas.isEmpty()) {
            return listOf(
                buildOneAiSpec(0, antennaPowers, epcFilter, singulation, durationMs),
            )
        }
        val powerByAntenna = antennaPowers.toMap()
        return antennas.map { antennaId ->
            // Only this antenna's power rides on its AISpec (plus any id-0
            // "all antennas" power entry, which applies everywhere).
            val powers = buildList {
                powerByAntenna[0]?.let { add(0 to it) }
                powerByAntenna[antennaId]?.let { add(antennaId to it) }
            }
            buildOneAiSpec(antennaId, powers, epcFilter, singulation, durationMs)
        }
    }

    /**
     * Per-antenna dwell for a periodic read window: split [readMs] evenly across
     * the enabled antennas so all are visited within one burst. Never below 1ms;
     * the whole window when a single (or no) antenna is enabled.
     */
    private fun perAntennaDwell(antennaMask: Int, readMs: Long): Long {
        val count = expandMask(antennaMask).size
        if (count <= 1) return readMs
        return (readMs / count).coerceAtLeast(1L)
    }

    private fun buildOneAiSpec(
        antennaId: Int,
        antennaPowers: List<Pair<Int, Int>>,
        epcFilter: EpcFilterSpec?,
        singulation: SingulationSetting?,
        durationMs: Long,
    ): AISpec {
        val antennaIds = UnsignedShortArray().apply { add(UnsignedShort(antennaId)) }
        return AISpec().apply {
            this.antennaIDs = antennaIds
            aiSpecStopTrigger = AISpecStopTrigger().apply {
                if (durationMs > 0L) {
                    aiSpecStopTriggerType = AISpecStopTriggerType(AISpecStopTriggerType.Duration)
                    durationTrigger = UnsignedInteger(durationMs)
                } else {
                    aiSpecStopTriggerType = AISpecStopTriggerType(AISpecStopTriggerType.Null)
                    durationTrigger = UnsignedInteger(0)
                }
            }
            addToInventoryParameterSpecList(
                InventoryParameterSpec().apply {
                    inventoryParameterSpecID = UnsignedShort(1)
                    protocolID = AirProtocols(AirProtocols.EPCGlobalClass1Gen2)
                    // Power AND filter/singulation ride on a SINGLE
                    // AntennaConfiguration for this antenna. The IDX-4000 rejects
                    // (M_ParameterError) a per-antenna power config (id N) plus a
                    // SEPARATE all-antennas (id 0) inventory-command config in the
                    // same InventoryParameterSpec — verified by probe: variant C
                    // (id1 power + id0 singulation) fails, variant D (both folded
                    // into one id=N config) succeeds. So merge them here.
                    val powerIndex = antennaPowers.firstOrNull { it.first == antennaId }?.second
                        ?: antennaPowers.firstOrNull { it.first == 0 }?.second
                    buildAntennaConfiguration(antennaId, powerIndex, epcFilter, singulation)?.let {
                        addToAntennaConfigurationList(it)
                    }
                }
            )
        }
    }

    /**
     * A single AntennaConfiguration for [antennaId] carrying — as needed — the
     * RFTransmitter (per-antenna power) AND the C1G2InventoryCommand (EPC filter
     * + Gen2 session/target). Folding both onto ONE config is required: the
     * IDX-4000 rejects a separate per-antenna power config plus an all-antennas
     * inventory-command config in the same InventoryParameterSpec (probe
     * variant C). Returns null when nothing at all is requested.
     *
     * [powerIndex] null ⇒ no RFTransmitter (reader-side power). [filter]/
     * [singulation] null ⇒ no C1G2InventoryCommand.
     */
    private fun buildAntennaConfiguration(
        antennaId: Int,
        powerIndex: Int?,
        filter: EpcFilterSpec?,
        singulation: SingulationSetting?,
    ): AntennaConfiguration? {
        if (powerIndex == null && filter == null && singulation == null) return null
        return AntennaConfiguration().apply {
            // antennaId 0 = applies to all antennas per LLRP §12.2.6.
            this.antennaID = UnsignedShort(antennaId)
            if (powerIndex != null) {
                rfTransmitter = RFTransmitter().apply {
                    transmitPower = UnsignedShort(powerIndex)
                    channelIndex = UnsignedShort(READER_MANAGED_CHANNEL)
                    hopTableID = UnsignedShort(READER_MANAGED_HOP_TABLE)
                }
            }
            if (filter != null || singulation != null) {
                addToAirProtocolInventoryCommandSettingsList(
                    C1G2InventoryCommand().apply {
                        // State-unaware: the reader manages the Gen2 A/B
                        // inventoried flag itself (standard "dual target"
                        // ping-pong). A single-target request still rides here via
                        // C1G2SingulationControl.session persistence.
                        tagInventoryStateAware = Bit(false)
                        if (filter != null) addToC1G2FilterList(buildC1G2Filter(filter))
                        if (singulation != null) {
                            c1G2SingulationControl = buildSingulationControl(singulation)
                        }
                    }
                )
            }
        }
    }

    /**
     * C1G2SingulationControl carrying the Gen2 session and (optional) tag
     * population. Session is a TwoBitField encoding the VALUE 0..3 — see
     * [sessionField] for the LTK bit-ordering quirk.
     */
    private fun buildSingulationControl(s: SingulationSetting): C1G2SingulationControl =
        C1G2SingulationControl().apply {
            session = sessionField(s.session)
            // Required field in the parameter; 0 ⇒ "reader picks" (unknown pop).
            tagPopulation = UnsignedShort(s.tagPopulation ?: 0)
            tagTransitTime = UnsignedInteger(0)
        }

    /**
     * Build a TwoBitField holding session VALUE [value] (0..3). In LTK's
     * TwoBitField, `intValue()` treats bit index 0 as the MSB (verified:
     * set(0) ⇒ 2, set(1) ⇒ 1), so set bit 0 for the 0x2 component and bit 1 for
     * the 0x1 component. The TwoBitField(String) ctor is unusable here (it parses
     * the string as a decimal int and rejects "10"/"11").
     */
    private fun sessionField(value: Int): TwoBitField = TwoBitField().apply {
        val v = value.coerceIn(0, 3)
        if (v and 0x2 != 0) set(0)
        if (v and 0x1 != 0) set(1)
    }

    private fun buildC1G2Filter(filter: EpcFilterSpec): C1G2Filter = C1G2Filter().apply {
        // Truncation disabled (0): report the full EPC, only use the mask to
        // select which tags participate.
        t = org.llrp.ltk.generated.enumerations.C1G2TruncateAction(
            org.llrp.ltk.generated.enumerations.C1G2TruncateAction.Do_Not_Truncate,
        )
        c1G2TagInventoryMask = C1G2TagInventoryMask().apply {
            // Memory bank 01 = EPC bank. TwoBitField bit index 1 set = binary 01.
            setMB(TwoBitField().apply { set(1) })
            pointer = UnsignedShort(filter.bitOffset)
            tagMask = BitArray_HEX(filter.pattern)
        }
        // Unaware action: matching tags → Select (participate), non-matching →
        // Unselect (excluded from inventory).
        c1G2TagInventoryStateUnawareFilterAction =
            C1G2TagInventoryStateUnawareFilterAction().apply {
                action = C1G2StateUnawareAction(C1G2StateUnawareAction.Select_Unselect)
            }
    }

    private fun buildReportSpec(reportOpSpecResults: Boolean): ROReportSpec = ROReportSpec().apply {
        roReportTrigger = ROReportTriggerType(
            ROReportTriggerType.Upon_N_Tags_Or_End_Of_ROSpec
        )
        n = UnsignedShort(1) // report every tag
        tagReportContentSelector = TagReportContentSelector().apply {
            enableROSpecID = Bit(false)
            enableSpecIndex = Bit(false)
            enableInventoryParameterSpecID = Bit(false)
            enableAntennaID = Bit(true)
            enableChannelIndex = Bit(true)
            enablePeakRSSI = Bit(true)
            enableFirstSeenTimestamp = Bit(true)
            enableLastSeenTimestamp = Bit(false)
            enableTagSeenCount = Bit(true)
            // During a write pass, surface the AccessSpec id so OpSpec results
            // (C1G2WriteOpSpecResult) ride along in the tag report.
            enableAccessSpecID = Bit(reportOpSpecResults)
        }
    }

    /**
     * Build an AccessSpec that runs a single `C1G2Write` OpSpec against the tag
     * whose EPC matches [targetEpcHex], writing [dataHexWord] (one 16-bit hex
     * word) into EPC-bank word [wordPointer]. Fires once per matching tag (op
     * count 1). Executes during the given [roSpecId]'s inventory rounds, so the
     * ROSpec must be running for the write to happen.
     *
     * Verified on hardware (2026-08): the IDX-4000 honors standard C1G2Write
     * AccessSpecs and returns a C1G2WriteOpSpecResult (see tools/llrp-probe).
     */
    fun buildWriteAccessSpec(
        accessSpecId: Long,
        roSpecId: Long,
        targetEpcHex: String,
        wordPointer: Int,
        dataHexWord: String,
    ): org.llrp.ltk.generated.messages.ADD_ACCESSSPEC {
        val epc = targetEpcHex.trim()
        // Target-tag match: the full EPC starting at bit 32 (after the 16-bit
        // CRC + 16-bit PC), exact match via an all-ones mask.
        return writeAccessSpec(
            accessSpecId = accessSpecId,
            roSpecId = roSpecId,
            target = epcBankTarget(EPC_CONTENT_BIT_OFFSET, epc),
            wordPointer = wordPointer,
            dataHexWord = dataHexWord,
            operationCount = 1, // fire once, then auto-disable
        )
    }

    /**
     * Build an AccessSpec that rewrites EPC-bank word [wordPointer] to
     * [dataHexWord] on EVERY tag whose current value of that word is
     * [matchHexWord] — all of them within one inventory pass, in parallel.
     *
     * No operation-count limit: the spec stays armed for the whole pass. A
     * rewritten tag no longer carries [matchHexWord], so it is not rewritten
     * twice.
     */
    fun buildRewriteAccessSpec(
        accessSpecId: Long,
        roSpecId: Long,
        wordPointer: Int,
        matchHexWord: String,
        dataHexWord: String,
    ): org.llrp.ltk.generated.messages.ADD_ACCESSSPEC = writeAccessSpec(
        accessSpecId = accessSpecId,
        roSpecId = roSpecId,
        target = epcBankTarget(wordPointer * 16, pad4(matchHexWord)),
        wordPointer = wordPointer,
        dataHexWord = dataHexWord,
        operationCount = null,
    )

    /** Match EPC-bank bits from [bitPointer] against [dataHex] (all-ones mask). */
    private fun epcBankTarget(bitPointer: Int, dataHex: String) =
        org.llrp.ltk.generated.parameters.C1G2TargetTag().apply {
            setMB(TwoBitField().apply { set(1) }) // bank 01 = EPC
            match = Bit(true)
            pointer = UnsignedShort(bitPointer)
            tagMask = BitArray_HEX("F".repeat(dataHex.length))
            tagData = BitArray_HEX(dataHex)
        }

    /**
     * A disabled AccessSpec writing [dataHexWord] into EPC-bank word
     * [wordPointer] of tags matching [target]. [operationCount] null = no limit.
     */
    private fun writeAccessSpec(
        accessSpecId: Long,
        roSpecId: Long,
        target: org.llrp.ltk.generated.parameters.C1G2TargetTag,
        wordPointer: Int,
        dataHexWord: String,
        operationCount: Int?,
    ): org.llrp.ltk.generated.messages.ADD_ACCESSSPEC {
        val tagSpec = org.llrp.ltk.generated.parameters.C1G2TagSpec().apply {
            addToC1G2TargetTagList(target)
        }
        val writeOp = org.llrp.ltk.generated.parameters.C1G2Write().apply {
            opSpecID = UnsignedShort(1)
            accessPassword = UnsignedInteger(0) // tags are unlocked (probe-confirmed)
            setMB(TwoBitField().apply { set(1) }) // bank 01 = EPC
            this.wordPointer = UnsignedShort(wordPointer)
            writeData = org.llrp.ltk.types.UnsignedShortArray_HEX(pad4(dataHexWord))
        }
        val accessCommand = org.llrp.ltk.generated.parameters.AccessCommand().apply {
            airProtocolTagSpec = tagSpec
            addToAccessCommandOpSpecList(writeOp)
        }
        val stopTrigger = org.llrp.ltk.generated.parameters.AccessSpecStopTrigger().apply {
            accessSpecStopTrigger =
                org.llrp.ltk.generated.enumerations.AccessSpecStopTriggerType(
                    if (operationCount != null) {
                        org.llrp.ltk.generated.enumerations.AccessSpecStopTriggerType.Operation_Count
                    } else {
                        org.llrp.ltk.generated.enumerations.AccessSpecStopTriggerType.Null
                    },
                )
            operationCountValue = UnsignedShort(operationCount ?: 0)
        }
        val spec = org.llrp.ltk.generated.parameters.AccessSpec().apply {
            accessSpecID = UnsignedInteger(accessSpecId)
            antennaID = UnsignedShort(0) // any antenna
            protocolID = AirProtocols(AirProtocols.EPCGlobalClass1Gen2)
            currentState = org.llrp.ltk.generated.enumerations.AccessSpecState(
                org.llrp.ltk.generated.enumerations.AccessSpecState.Disabled,
            )
            this.roSpecID = UnsignedInteger(roSpecId)
            accessSpecStopTrigger = stopTrigger
            this.accessCommand = accessCommand
        }
        return org.llrp.ltk.generated.messages.ADD_ACCESSSPEC().apply { accessSpec = spec }
    }

    /**
     * SET_READER_CONFIG carrying an AccessReportSpec so OpSpec results are
     * reported promptly (End_Of_AccessSpec). Sent before a write pass.
     */
    fun accessReportConfig(): SET_READER_CONFIG {
        val ars = org.llrp.ltk.generated.parameters.AccessReportSpec().apply {
            accessReportTrigger =
                org.llrp.ltk.generated.enumerations.AccessReportTriggerType(
                    org.llrp.ltk.generated.enumerations.AccessReportTriggerType.Whenever_ROReport_Is_Generated,
                )
        }
        return SET_READER_CONFIG().apply {
            resetToFactoryDefault = Bit(false)
            accessReportSpec = ars
        }
    }

    /** Pad/truncate a hex word to exactly 4 hex chars (16 bits). */
    private fun pad4(hex: String): String {
        val h = hex.trim().removePrefix("0x").removePrefix("0X")
        return when {
            h.length >= 4 -> h.substring(0, 4)
            else -> h.padStart(4, '0')
        }
    }

    private fun expandMask(mask: Int): List<Int> {
        if (mask <= 0) return emptyList()
        val out = ArrayList<Int>()
        for (bit in 0 until 16) {
            if ((mask shr bit) and 0x1 == 1) out += (bit + 1)
        }
        return out
    }
}
