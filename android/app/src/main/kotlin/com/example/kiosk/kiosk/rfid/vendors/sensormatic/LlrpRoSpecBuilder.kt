package com.example.kiosk.kiosk.rfid.vendors.sensormatic

import org.llrp.ltk.generated.enumerations.AISpecStopTriggerType
import org.llrp.ltk.generated.enumerations.AirProtocols
import org.llrp.ltk.generated.enumerations.ROReportTriggerType
import org.llrp.ltk.generated.enumerations.ROSpecStartTriggerType
import org.llrp.ltk.generated.enumerations.ROSpecState
import org.llrp.ltk.generated.enumerations.ROSpecStopTriggerType
import org.llrp.ltk.generated.parameters.AISpec
import org.llrp.ltk.generated.parameters.AISpecStopTrigger
import org.llrp.ltk.generated.parameters.InventoryParameterSpec
import org.llrp.ltk.generated.parameters.PeriodicTriggerValue
import org.llrp.ltk.generated.parameters.ROBoundarySpec
import org.llrp.ltk.generated.parameters.ROReportSpec
import org.llrp.ltk.generated.parameters.ROSpec
import org.llrp.ltk.generated.parameters.ROSpecStartTrigger
import org.llrp.ltk.generated.parameters.ROSpecStopTrigger
import org.llrp.ltk.generated.parameters.TagReportContentSelector
import org.llrp.ltk.types.Bit
import org.llrp.ltk.types.UnsignedInteger
import org.llrp.ltk.types.UnsignedShort
import org.llrp.ltk.types.UnsignedShortArray

/**
 * Builds the "continuous inventory" ROSpec the kiosk uses:
 *   - start immediately on ENABLE_ROSPEC,
 *   - never auto-stop (host-driven via STOP_ROSPEC),
 *   - one InventoryParameterSpec with protocolID only — the IDX-4000
 *     firmware rejects ANY AntennaConfiguration here (M_ParameterError) and
 *     rejects per-antenna power/session overrides via SET_READER_CONFIG
 *     (M_OverflowParameter). Power and session are reader-side configuration.
 *   - report on every tag (N=1) with RSSI, antenna, channel, timestamp and
 *     seen-count.
 *
 * `txPowerIndex` is currently unused by the Sensormatic driver; kept in the
 * signature so other vendors with stricter LLRP conformance can plug in.
 */
object LlrpRoSpecBuilder {

    fun continuousInventory(
        roSpecId: Long,
        antennaMask: Int,
        txPowerIndex: Int,
    ): ROSpec {
        return ROSpec().apply {
            roSpecID = UnsignedInteger(roSpecId)
            priority = org.llrp.ltk.types.UnsignedByte(0)
            currentState = ROSpecState(ROSpecState.Disabled)
            roBoundarySpec = buildImmediateBoundary()
            addToSpecParameterList(buildAiSpec(antennaMask, txPowerIndex, durationMs = 0L))
            roReportSpec = buildReportSpec()
        }
    }

    /**
     * Self-cycling "duty cycle" ROSpec: the reader restarts inventory every
     * (readMs + idleMs) via a Periodic start trigger, and each run stops after
     * readMs via the AISpec duration stop trigger — so the gap between the read
     * window ending and the next periodic restart is the idle window.
     *
     * NOTE: this uses the LLRP `Periodic` ROSpec start trigger. Standard LLRP
     * supports it, but the IDX-4000 firmware has been observed to reject other
     * standard parameters (AntennaConfiguration, per-antenna power). If ADD_ROSPEC
     * returns a ParameterError, use the host-timed duty mode instead.
     */
    fun periodicInventory(
        roSpecId: Long,
        antennaMask: Int,
        txPowerIndex: Int,
        readMs: Long,
        idleMs: Long,
    ): ROSpec {
        val periodMs = readMs + idleMs
        return ROSpec().apply {
            roSpecID = UnsignedInteger(roSpecId)
            priority = org.llrp.ltk.types.UnsignedByte(0)
            currentState = ROSpecState(ROSpecState.Disabled)
            roBoundarySpec = buildPeriodicBoundary(periodMs)
            // Each read burst lasts readMs, enforced by the AISpec duration stop.
            addToSpecParameterList(buildAiSpec(antennaMask, txPowerIndex, durationMs = readMs))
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
            // Offset 0 = first read starts immediately; Period = full cycle.
            // No UTCTimestamp: timing is relative to message receipt, which does
            // not require the reader to expose a UTC clock.
            periodicTriggerValue = PeriodicTriggerValue().apply {
                offset = UnsignedInteger(0)
                period = UnsignedInteger(periodMs)
            }
        }
        // The ROSpec itself never force-stops; each run ends via the AISpec
        // duration, and the periodic trigger schedules the next run.
        roSpecStopTrigger = ROSpecStopTrigger().apply {
            roSpecStopTriggerType = ROSpecStopTriggerType(ROSpecStopTriggerType.Null)
            durationTriggerValue = UnsignedInteger(0)
        }
    }

    private fun buildAiSpec(antennaMask: Int, txPowerIndex: Int, durationMs: Long): AISpec {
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
                    // Read burst lasts durationMs, then the AISpec (and thus the
                    // ROSpec run) ends; the periodic trigger restarts it later.
                    aiSpecStopTriggerType = AISpecStopTriggerType(AISpecStopTriggerType.Duration)
                    durationTrigger = UnsignedInteger(durationMs)
                } else {
                    // Null → run until the parent ROSpec stops (continuous read
                    // or host-toggled STOP_ROSPEC).
                    aiSpecStopTriggerType = AISpecStopTriggerType(AISpecStopTriggerType.Null)
                    durationTrigger = UnsignedInteger(0)
                }
            }
            addToInventoryParameterSpecList(
                InventoryParameterSpec().apply {
                    inventoryParameterSpecID = UnsignedShort(1)
                    protocolID = AirProtocols(AirProtocols.EPCGlobalClass1Gen2)
                    // NOTE: IDX-4000 firmware rejects ANY AntennaConfiguration
                    // here with M_ParameterError — power/session control via
                    // LLRP is firmware-locked. Reader uses its own configured
                    // power (set on the reader's web UI). txPowerIndex is
                    // intentionally unused for this vendor.
                }
            )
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
