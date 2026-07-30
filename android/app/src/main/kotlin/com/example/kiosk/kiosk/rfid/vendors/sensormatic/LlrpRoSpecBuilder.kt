package com.example.kiosk.kiosk.rfid.vendors.sensormatic

import org.llrp.ltk.generated.enumerations.AISpecStopTriggerType
import org.llrp.ltk.generated.enumerations.AirProtocols
import org.llrp.ltk.generated.enumerations.ROReportTriggerType
import org.llrp.ltk.generated.enumerations.ROSpecStartTriggerType
import org.llrp.ltk.generated.enumerations.ROSpecState
import org.llrp.ltk.generated.enumerations.ROSpecStopTriggerType
import org.llrp.ltk.generated.enumerations.C1G2StateUnawareAction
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
 * Builds the "continuous inventory" ROSpec the kiosk uses:
 *   - start immediately on ENABLE_ROSPEC,
 *   - never auto-stop (host-driven via STOP_ROSPEC),
 *   - one InventoryParameterSpec, optionally carrying per-antenna
 *     AntennaConfiguration/RFTransmitter for TX power,
 *   - report on every tag (N=1) with RSSI, antenna, channel, timestamp and
 *     seen-count.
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
    ): ROSpec {
        return ROSpec().apply {
            roSpecID = UnsignedInteger(roSpecId)
            priority = org.llrp.ltk.types.UnsignedByte(0)
            currentState = ROSpecState(ROSpecState.Disabled)
            roBoundarySpec = buildImmediateBoundary()
            addToSpecParameterList(
                buildAiSpec(antennaMask, antennaPowers, epcFilter, singulation, durationMs = 0L),
            )
            roReportSpec = buildReportSpec()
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
        val periodMs = readMs + idleMs
        return ROSpec().apply {
            roSpecID = UnsignedInteger(roSpecId)
            priority = org.llrp.ltk.types.UnsignedByte(0)
            currentState = ROSpecState(ROSpecState.Disabled)
            roBoundarySpec = buildPeriodicBoundary(periodMs)
            addToSpecParameterList(
                buildAiSpec(antennaMask, antennaPowers, epcFilter, singulation, durationMs = readMs),
            )
            roReportSpec = buildReportSpec()
        }
    }

    private fun buildImmediateBoundary(): ROBoundarySpec = ROBoundarySpec().apply {
        roSpecStartTrigger = ROSpecStartTrigger().apply {
            roSpecStartTriggerType = ROSpecStartTriggerType(ROSpecStartTriggerType.Immediate)
        }
        roSpecStopTrigger = ROSpecStopTrigger().apply {
            roSpecStopTriggerType = ROSpecStopTriggerType(ROSpecStopTriggerType.Null)
            durationTriggerValue = UnsignedInteger(0)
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

    private fun buildAiSpec(
        antennaMask: Int,
        antennaPowers: List<Pair<Int, Int>>,
        epcFilter: EpcFilterSpec?,
        singulation: SingulationSetting?,
        durationMs: Long,
    ): AISpec {
        val antennas = expandMask(antennaMask)
        val antennaIds = UnsignedShortArray()
        if (antennas.isEmpty()) {
            // "0" means "all antennas" in LLRP.
            antennaIds.add(UnsignedShort(0))
        } else {
            antennas.forEach { antennaIds.add(UnsignedShort(it)) }
        }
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
                    // Per-antenna power. IDX-4000 verified to accept this when
                    // ChannelIndex/HopTableID = 0 (reader-managed hopping).
                    antennaPowers.forEach { (antennaId, powerIndex) ->
                        addToAntennaConfigurationList(
                            buildAntennaConfiguration(antennaId, powerIndex),
                        )
                    }
                    // Reader-side EPC filter AND Gen2 session/target ride on a
                    // single all-antennas (id 0) AntennaConfiguration whose one
                    // C1G2InventoryCommand carries both (LLRP allows at most one
                    // C1G2InventoryCommand per antenna config, so they must merge).
                    buildInventoryControlConfiguration(epcFilter, singulation)?.let {
                        addToAntennaConfigurationList(it)
                    }
                }
            )
        }
    }

    private fun buildAntennaConfiguration(
        antennaId: Int,
        powerIndex: Int,
    ): AntennaConfiguration = AntennaConfiguration().apply {
        // antennaId 0 = applies to all antennas per LLRP §12.2.6.
        this.antennaID = UnsignedShort(antennaId)
        rfTransmitter = RFTransmitter().apply {
            transmitPower = UnsignedShort(powerIndex)
            channelIndex = UnsignedShort(READER_MANAGED_CHANNEL)
            hopTableID = UnsignedShort(READER_MANAGED_HOP_TABLE)
        }
    }

    /**
     * All-antennas (id 0) AntennaConfiguration carrying the reader-side EPC
     * filter and/or the Gen2 session/target control, both inside a single
     * C1G2InventoryCommand (LLRP permits only one per antenna config, so the two
     * features share it). Returns null when neither is requested — nothing to add.
     *
     *  - [filter]: a C1G2Filter that keeps only EPCs matching the pattern;
     *    non-matching tags are unselected and never reach the host.
     *  - [singulation]: a C1G2SingulationControl setting the Gen2 session (and
     *    tag population). A short-persistence session (S0) plus reader-managed
     *    ("dual") singulation keeps overlapping antennas all re-reporting a tag
     *    instead of the first one flipping it to B and silencing the rest.
     */
    private fun buildInventoryControlConfiguration(
        filter: EpcFilterSpec?,
        singulation: SingulationSetting?,
    ): AntennaConfiguration? {
        if (filter == null && singulation == null) return null
        return AntennaConfiguration().apply {
            antennaID = UnsignedShort(0) // all antennas
            addToAirProtocolInventoryCommandSettingsList(
                C1G2InventoryCommand().apply {
                    // State-unaware: the reader manages the Gen2 A/B inventoried
                    // flag itself (the standard "dual target" ping-pong) rather
                    // than the host driving it. A single-target request still
                    // rides here via C1G2SingulationControl.session persistence.
                    tagInventoryStateAware = Bit(false)
                    if (filter != null) addToC1G2FilterList(buildC1G2Filter(filter))
                    if (singulation != null) {
                        c1G2SingulationControl = buildSingulationControl(singulation)
                    }
                }
            )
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

    private fun buildReportSpec(): ROReportSpec = ROReportSpec().apply {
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
            enableAccessSpecID = Bit(false)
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
