package com.example.kiosk.kiosk.rfid.vendors.sensormatic

import android.util.Log
import com.example.kiosk.kiosk.rfid.DutyCycle
import com.example.kiosk.kiosk.rfid.ReaderEventSink
import org.llrp.ltk.generated.enumerations.GetReaderCapabilitiesRequestedData
import org.llrp.ltk.generated.enumerations.KeepaliveTriggerType
import org.llrp.ltk.generated.enumerations.StatusCode
import org.llrp.ltk.generated.messages.ADD_ROSPEC
import org.llrp.ltk.generated.messages.ADD_ROSPEC_RESPONSE
import org.llrp.ltk.generated.messages.DELETE_ROSPEC
import org.llrp.ltk.generated.messages.DISABLE_ROSPEC
import org.llrp.ltk.generated.messages.ENABLE_ROSPEC
import org.llrp.ltk.generated.messages.GET_READER_CAPABILITIES
import org.llrp.ltk.generated.messages.GET_READER_CAPABILITIES_RESPONSE
import org.llrp.ltk.generated.messages.KEEPALIVE
import org.llrp.ltk.generated.messages.READER_EVENT_NOTIFICATION
import org.llrp.ltk.generated.messages.RO_ACCESS_REPORT
import org.llrp.ltk.generated.messages.SET_READER_CONFIG
import org.llrp.ltk.generated.messages.START_ROSPEC
import org.llrp.ltk.generated.messages.STOP_ROSPEC
import org.llrp.ltk.generated.parameters.EPCData
import org.llrp.ltk.generated.parameters.EPC_96
import org.llrp.ltk.generated.parameters.KeepaliveSpec
import org.llrp.ltk.generated.parameters.ReaderEventNotificationSpec
import org.llrp.ltk.generated.parameters.RegulatoryCapabilities
import org.llrp.ltk.generated.parameters.TagReportData
import org.llrp.ltk.generated.parameters.UHFBandCapabilities
import org.llrp.ltk.net.LLRPConnectionAttemptFailedException
import org.llrp.ltk.net.LLRPConnector
import org.llrp.ltk.net.LLRPEndpoint
import org.llrp.ltk.types.Bit
import org.llrp.ltk.types.LLRPMessage
import org.llrp.ltk.types.UnsignedInteger
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * LLRP client for the IDX-4000 family. Pure LTK — no vendor extensions.
 *
 * Lifecycle:
 *   connect() → opens TCP, configures reader, adds the ROSpec (disabled),
 *               emits CONNECTED, then IDLE.
 *   startInventory() → enables + starts the ROSpec, emits READING.
 *   stopInventory()  → stops + disables the ROSpec, emits IDLE.
 *   close()          → deletes the ROSpec, closes the socket.
 *
 * RO_ACCESS_REPORT batches are forwarded to [sink] as tag events. Duplicate
 * suppression (if requested) is centralised in [ReaderEventSink].
 */
class LlrpClient(
    private val host: String,
    private val port: Int,
    private val antennaMask: Int,
    private val txPowerDbm: Double,
    private val sink: ReaderEventSink,
) : LLRPEndpoint {

    private val connector = LLRPConnector(this, host, port)
    @Volatile private var closed = false

    /** Reader capabilities captured at connect; needed to rebuild the ROSpec. */
    private var capabilities: CapabilitiesSummary? = null

    // --- host-mode duty cycle state ---------------------------------------
    // A single-thread scheduler that toggles START/STOP_ROSPEC on the read/idle
    // windows. Null when reading continuously. All access guarded by [dutyLock].
    private val dutyLock = Any()
    private var dutyScheduler: ScheduledExecutorService? = null
    private var dutyTask: ScheduledFuture<*>? = null
    /** Bumped on every start/stop so a stale scheduled tick becomes a no-op. */
    private var dutyGeneration = 0

    fun connect() {
        try {
            connector.connect(CONNECT_TIMEOUT_MS.toLong())
        } catch (e: LLRPConnectionAttemptFailedException) {
            // A concurrent cancelConnect() disconnects the MINA session, which
            // surfaces here as a failed attempt. Treat that as a clean cancel
            // rather than an error so the UI doesn't flash a spurious failure.
            if (closed) throw CancelledException()
            throw IllegalStateException("LLRP connect to $host:$port failed: ${e.message}", e)
        }

        // The socket opened, but a cancel may have landed in the meantime.
        if (closed) {
            try { connector.disconnect() } catch (_: Throwable) {}
            throw CancelledException()
        }

        sink.emitStatus(ReaderEventSink.Status.CONNECTED)

        val caps = fetchCapabilitiesAndLog()
        capabilities = caps
        configureReader()
        addRoSpec(caps, dutyCycle = null)
        sink.emitStatus(ReaderEventSink.Status.IDLE)
    }

    /**
     * Abort an in-flight [connect] from another thread. Closing the MINA
     * session unblocks the connector's timeout wait immediately, so a bad host/
     * IP no longer forces the caller to sit through the full connect timeout.
     * Safe to call before, during, or after [connect].
     */
    fun cancelConnect() {
        closed = true
        try { connector.disconnect() } catch (_: Throwable) {}
    }

    /**
     * Start inventory.
     *
     * - [dutyCycle] == null → read continuously (enable + start once).
     * - mode NATIVE → rebuild the ROSpec with an LLRP Periodic start trigger +
     *   AISpec duration so the *reader* self-cycles, then enable + start once.
     * - mode HOST → keep the continuous ROSpec and toggle START/STOP_ROSPEC on
     *   a host timer (read window on, idle window off, repeating).
     */
    fun startInventory(dutyCycle: DutyCycle?) {
        // Any previous host-mode loop must be torn down first.
        cancelDutyLoop()
        // Clear dedup state so each inventory run starts fresh. Also lift any
        // per-run dedup suppression left by a previous NATIVE activation.
        sink.setDedupSuppressedForRun(false)
        sink.resetDedup()

        when {
            dutyCycle == null -> {
                ensureRoSpec(dutyCycle = null)
                enableAndStart()
            }
            dutyCycle.mode == DutyCycle.Mode.NATIVE -> {
                // Reader self-cycles: rebuild the ROSpec with the periodic trigger.
                // The host never sees window boundaries here, so it cannot reset
                // dedup per window. When re-reading each window is requested,
                // suppress cross-window dedup entirely (the periodic ROSpec still
                // de-dupes within a single read window in firmware).
                sink.setDedupSuppressedForRun(dutyCycle.rereadOnCycle)
                ensureRoSpec(dutyCycle)
                enableAndStart()
                Log.i(
                    TAG,
                    "native duty cycle: read=${dutyCycle.readMs}ms " +
                        "idle=${dutyCycle.idleMs}ms rereadOnCycle=${dutyCycle.rereadOnCycle}",
                )
            }
            else -> {
                // HOST mode: continuous ROSpec + host-timed start/stop loop.
                ensureRoSpec(dutyCycle = null)
                startHostDutyLoop(dutyCycle)
                Log.i(
                    TAG,
                    "host duty cycle: read=${dutyCycle.readMs}ms " +
                        "idle=${dutyCycle.idleMs}ms rereadOnCycle=${dutyCycle.rereadOnCycle}",
                )
            }
        }
        // Status is READING for the whole activation (the pauses are internal).
        sink.emitStatus(ReaderEventSink.Status.READING)
    }

    fun stopInventory() {
        cancelDutyLoop()
        try { send(STOP_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        try { send(DISABLE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        sink.emitStatus(ReaderEventSink.Status.IDLE)
    }

    private fun enableAndStart() {
        send(ENABLE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
        send(START_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
    }

    /**
     * Ensure the active ROSpec matches the requested [dutyCycle] shape. The
     * ROSpec added at connect is continuous; NATIVE mode needs a periodic one,
     * so we delete and re-add when the shape differs. Called on the service's
     * single executor thread, so no extra locking is needed for the LLRP send.
     */
    private fun ensureRoSpec(dutyCycle: DutyCycle?) {
        val caps = capabilities ?: return
        // Always rebuild to the requested shape — cheap, and avoids tracking the
        // "currently installed" shape across start/stop.
        try { send(STOP_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        try { send(DISABLE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        try { send(DELETE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        addRoSpec(caps, dutyCycle)
    }

    // --- host-mode duty loop ----------------------------------------------

    private fun startHostDutyLoop(duty: DutyCycle) {
        synchronized(dutyLock) {
            val gen = ++dutyGeneration
            val scheduler = Executors.newSingleThreadScheduledExecutor()
            dutyScheduler = scheduler
            // Kick off the first read window immediately; the runnable
            // re-schedules itself to form the read→idle→read cycle.
            dutyTask = scheduler.schedule(
                dutyReadRunnable(scheduler, duty, gen),
                0L,
                TimeUnit.MILLISECONDS,
            )
        }
    }

    /** Begins a read window, then schedules the pause. */
    private fun dutyReadRunnable(
        scheduler: ScheduledExecutorService,
        duty: DutyCycle,
        gen: Int,
    ): Runnable = Runnable {
        if (!isDutyCurrent(gen)) return@Runnable
        // Re-reading each window: clear the seen-set so a tag still on the
        // antenna is reported again in this window. Done before START_ROSPEC so
        // no read of the new window can slip through against the stale set.
        if (duty.rereadOnCycle) sink.resetDedup()
        try {
            enableAndStart()
        } catch (t: Throwable) {
            Log.w(TAG, "duty read start failed: ${t.message}")
        }
        synchronized(dutyLock) {
            if (!isDutyCurrent(gen)) return@synchronized
            dutyTask = scheduler.schedule(
                dutyPauseRunnable(scheduler, duty, gen),
                duty.readMs,
                TimeUnit.MILLISECONDS,
            )
        }
    }

    /** Ends the read window (stop+disable), then schedules the next read. */
    private fun dutyPauseRunnable(
        scheduler: ScheduledExecutorService,
        duty: DutyCycle,
        gen: Int,
    ): Runnable = Runnable {
        if (!isDutyCurrent(gen)) return@Runnable
        try {
            send(STOP_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
            send(DISABLE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
        } catch (t: Throwable) {
            Log.w(TAG, "duty read stop failed: ${t.message}")
        }
        synchronized(dutyLock) {
            if (!isDutyCurrent(gen)) return@synchronized
            dutyTask = scheduler.schedule(
                dutyReadRunnable(scheduler, duty, gen),
                duty.idleMs,
                TimeUnit.MILLISECONDS,
            )
        }
    }

    private fun isDutyCurrent(gen: Int): Boolean =
        synchronized(dutyLock) { gen == dutyGeneration && !closed }

    /** Tear down any running host-mode loop. Idempotent. */
    private fun cancelDutyLoop() {
        synchronized(dutyLock) {
            dutyGeneration++ // invalidate any in-flight ticks
            dutyTask?.cancel(false)
            dutyTask = null
            dutyScheduler?.shutdownNow()
            dutyScheduler = null
        }
    }

    fun close() {
        if (closed) return
        cancelDutyLoop()
        closed = true
        try {
            send(STOP_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
            send(DISABLE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
            send(DELETE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
        } catch (_: Throwable) {
            // best-effort cleanup
        }
        try { connector.disconnect() } catch (_: Throwable) {}
        sink.emitStatus(ReaderEventSink.Status.OFFLINE)
    }

    // --- setup helpers -----------------------------------------------------

    /**
     * Pulls device + regulatory caps so we know the antenna count and (if
     * the firmware reports it) the actual TransmitPowerLevelTable for a
     * better dBm→index mapping. The IDX-4000 firmware tested in the field
     * returns empty responses — that's tolerated and we fall back to a
     * conservative default.
     */
    private fun fetchCapabilitiesAndLog(): CapabilitiesSummary {
        var maxIndex = DEFAULT_POWER_INDEX
        var antennaCount = 1
        var powerTable: List<Pair<Int, Int>> = emptyList()

        queryCaps(GetReaderCapabilitiesRequestedData.General_Device_Capabilities)
            ?.getGeneralDeviceCapabilities()?.let { gen ->
                antennaCount = gen.getMaxNumberOfAntennaSupported()?.toInteger() ?: 1
                Log.i(
                    TAG,
                    "reader: mfr=${gen.getDeviceManufacturerName()?.toInteger()} " +
                        "model=${gen.getModelName()?.toInteger()} " +
                        "fw=${gen.getReaderFirmwareVersion()} antennas=$antennaCount",
                )
            } ?: Log.w(TAG, "reader did not report GeneralDeviceCapabilities")

        val reg: RegulatoryCapabilities? =
            queryCaps(GetReaderCapabilitiesRequestedData.Regulatory_Capabilities)
                ?.getRegulatoryCapabilities()
        val uhf: UHFBandCapabilities? = reg?.getUHFBandCapabilities()
        uhf?.getTransmitPowerLevelTableEntryList()?.let { table ->
            powerTable = table.mapNotNull { entry ->
                val idx = entry.getIndex()?.toInteger() ?: return@mapNotNull null
                val cdbm = entry.getTransmitPowerValue()?.toInteger() ?: return@mapNotNull null
                idx to cdbm
            }
            Log.i(TAG, "powerTable: ${powerTable.joinToString(", ") { "idx=${it.first}:${it.second}cdBm" }}")
            powerTable.maxOfOrNull { it.first }?.let { maxIndex = it }
        } ?: Log.w(TAG, "reader did not report TransmitPowerLevelTable")

        return CapabilitiesSummary(
            maxPowerIndex = maxIndex,
            antennaCount = antennaCount,
            powerTable = powerTable,
        )
    }

    private fun queryCaps(which: Int): GET_READER_CAPABILITIES_RESPONSE? {
        return try {
            val req = GET_READER_CAPABILITIES().apply {
                requestedData = GetReaderCapabilitiesRequestedData(which)
            }
            send(req) as? GET_READER_CAPABILITIES_RESPONSE
        } catch (t: Throwable) {
            Log.w(TAG, "GET_READER_CAPABILITIES($which) failed: ${t.message}")
            null
        }
    }

    /**
     * Bare-minimum reader config: keepalives only. We deliberately do NOT
     * push session/power through SET_READER_CONFIG — on the IDX-4000 the
     * firmware rejects such overrides with M_OverflowParameter. Per-antenna
     * power instead rides on the AntennaConfiguration inside each
     * InventoryParameterSpec (see LlrpRoSpecBuilder).
     */
    private fun configureReader() {
        val cfg = SET_READER_CONFIG().apply {
            resetToFactoryDefault = Bit(false)
            keepaliveSpec = KeepaliveSpec().apply {
                keepaliveTriggerType = KeepaliveTriggerType(KeepaliveTriggerType.Periodic)
                periodicTriggerValue = UnsignedInteger(KEEPALIVE_MS)
            }
            readerEventNotificationSpec = ReaderEventNotificationSpec()
        }
        try {
            send(cfg)
        } catch (t: Throwable) {
            Log.w(TAG, "SET_READER_CONFIG (keepalive) warning: ${t.message}")
        }
    }

    private fun addRoSpec(caps: CapabilitiesSummary, dutyCycle: DutyCycle?) {
        // Clamp the user's mask to antennas that actually exist — an
        // AntennaConfiguration referencing a non-existent antenna is a common
        // cause of M_ParameterError on ADD_ROSPEC.
        val effectiveMask = if (caps.antennaCount > 0) {
            val readerMask = (1 shl caps.antennaCount) - 1
            antennaMask and readerMask
        } else antennaMask
        val powerIndex = mapDbmToIndex(txPowerDbm, caps)
        // Build a periodic (self-cycling) ROSpec only for NATIVE duty mode;
        // otherwise the continuous ROSpec (host-mode toggles it, or it just
        // runs free for continuous read).
        val useNativePeriodic = dutyCycle?.mode == DutyCycle.Mode.NATIVE
        Log.i(
            TAG,
            "ROSpec: powerDbm=$txPowerDbm → powerIdx=$powerIndex " +
                "rawMask=0x${antennaMask.toString(16)} effMask=0x${effectiveMask.toString(16)} " +
                "antennaCount=${caps.antennaCount} " +
                "periodic=$useNativePeriodic",
        )
        val spec = if (useNativePeriodic) {
            LlrpRoSpecBuilder.periodicInventory(
                roSpecId = ROSPEC_ID,
                antennaMask = effectiveMask,
                txPowerIndex = powerIndex,
                readMs = dutyCycle!!.readMs,
                idleMs = dutyCycle.idleMs,
            )
        } else {
            LlrpRoSpecBuilder.continuousInventory(
                roSpecId = ROSPEC_ID,
                antennaMask = effectiveMask,
                txPowerIndex = powerIndex,
            )
        }
        val req = ADD_ROSPEC().apply { setROSpec(spec) }
        val resp = send(req) as? ADD_ROSPEC_RESPONSE
        val llrpStatus = resp?.getLLRPStatus()
        val statusInt = llrpStatus?.getStatusCode()?.toInteger()
        if (statusInt != null && statusInt != StatusCode.M_Success) {
            throw IllegalStateException(
                "ADD_ROSPEC failed: ${describeLlrpStatus(llrpStatus)}"
            )
        }
    }

    /**
     * If the reader reported a power table, pick the entry whose advertised
     * dBm is closest to the requested value. Otherwise return a conservative
     * default (1 = lowest valid index per LLRP) and let the reader clamp.
     *
     * Power table values are in centi-dBm per LLRP 1.1.
     */
    private fun mapDbmToIndex(dbm: Double, caps: CapabilitiesSummary): Int {
        if (caps.powerTable.isEmpty()) return DEFAULT_POWER_INDEX
        val targetCdbm = (dbm * 100).toInt()
        return caps.powerTable
            .minByOrNull { kotlin.math.abs(it.second - targetCdbm) }
            ?.first
            ?: DEFAULT_POWER_INDEX
    }

    private fun describeLlrpStatus(
        status: org.llrp.ltk.generated.parameters.LLRPStatus,
    ): String {
        val parts = mutableListOf<String>()
        status.getStatusCode()?.let { parts += "code=$it" }
        status.getErrorDescription()?.toString()?.takeIf { it.isNotBlank() }?.let {
            parts += "desc=\"$it\""
        }
        status.getParameterError()?.let { pe ->
            parts += "paramErr(type=${pe.getParameterType()?.toInteger()}, " +
                "code=${pe.getErrorCode()})"
            pe.getFieldError()?.let { fe ->
                parts += "fieldErr(num=${fe.getFieldNum()?.toInteger()}, " +
                    "code=${fe.getErrorCode()})"
            }
        }
        status.getFieldError()?.let { fe ->
            parts += "fieldErr(num=${fe.getFieldNum()?.toInteger()}, " +
                "code=${fe.getErrorCode()})"
        }
        return parts.joinToString(" ")
    }

    // LLRP transactions must not interleave: the host-mode duty loop runs on
    // its own scheduler thread and issues START/STOP_ROSPEC while the service
    // executor may also send. Serialize all sends on one monitor.
    private val sendLock = Any()

    private fun send(msg: LLRPMessage): LLRPMessage? {
        if (closed) throw IllegalStateException("Client closed")
        return synchronized(sendLock) {
            connector.transact(msg, TRANSACT_TIMEOUT_MS.toLong())
        }
    }

    // --- LLRPEndpoint callbacks (LTK invokes these on its own thread) ----

    override fun messageReceived(message: LLRPMessage) {
        when (message) {
            is RO_ACCESS_REPORT -> handleReport(message)
            is READER_EVENT_NOTIFICATION -> { /* could surface connection events here */ }
            is KEEPALIVE -> { /* LTK ACKs automatically */ }
            else -> { /* other async messages ignored */ }
        }
    }

    override fun errorOccured(s: String) {
        Log.e(TAG, "LTK error: $s")
        sink.emitError(s, code = "LTK_ERROR", fatal = false)
    }

    private fun handleReport(report: RO_ACCESS_REPORT) {
        val tags = report.tagReportDataList ?: return
        if (tags.isEmpty()) return
        val out = ArrayList<Map<String, Any?>>(tags.size)
        for (data in tags) {
            out += toTagMap(data) ?: continue
        }
        sink.emitTags(out)
    }

    private fun toTagMap(data: TagReportData): Map<String, Any?>? {
        val epcParam = data.getEPCParameter() ?: return null
        val epcHex = when (epcParam) {
            is EPC_96 -> epcParam.getEPC().toString().uppercase(Locale.US)
            is EPCData -> epcParam.getEPC().toString().uppercase(Locale.US)
            else -> epcParam.toString().uppercase(Locale.US)
        }
        val readMicros = data.getFirstSeenTimestampUTC()?.getMicroseconds()?.toLong()
        return mapOf(
            "epc" to epcHex,
            "readTime" to (readMicros?.let { microsToIso(it) } ?: nowIso()),
            "rssi" to data.getPeakRSSI()?.getPeakRSSI()?.toInteger(),
            "antenna" to data.getAntennaID()?.getAntennaID()?.toInteger(),
            "channelIndex" to data.getChannelIndex()?.getChannelIndex()?.toInteger(),
            "tagSeenCount" to data.getTagSeenCount()?.getTagCount()?.toInteger(),
        )
    }

    private fun microsToIso(micros: Long): String {
        val date = Date(micros / 1000L)
        return isoFormatter.get()!!.format(date)
    }

    private fun nowIso(): String = isoFormatter.get()!!.format(Date())

    /** Thrown by [connect] when [cancelConnect] aborted the attempt. */
    class CancelledException : Exception("LLRP connect cancelled")

    private data class CapabilitiesSummary(
        val maxPowerIndex: Int,
        val antennaCount: Int,
        /** (index, centi-dBm) pairs from the reader, in declaration order. */
        val powerTable: List<Pair<Int, Int>>,
    )

    companion object {
        private const val TAG = "LlrpClient"
        private const val ROSPEC_ID = 1L
        private const val CONNECT_TIMEOUT_MS = 8_000
        private const val TRANSACT_TIMEOUT_MS = 8_000
        private const val KEEPALIVE_MS = 10_000L
        private const val DEFAULT_POWER_INDEX = 1

        private val isoFormatter = object : ThreadLocal<SimpleDateFormat>() {
            override fun initialValue(): SimpleDateFormat {
                return SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }
            }
        }
    }
}
