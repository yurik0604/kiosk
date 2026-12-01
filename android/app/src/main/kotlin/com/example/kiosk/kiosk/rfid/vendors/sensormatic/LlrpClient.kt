package com.example.kiosk.kiosk.rfid.vendors.sensormatic

import android.util.Log
import com.example.kiosk.kiosk.rfid.DutyCycle
import com.example.kiosk.kiosk.rfid.EpcWordRewrite
import com.example.kiosk.kiosk.rfid.ReaderEventSink
import com.example.kiosk.kiosk.rfid.TagWriteResult
import org.llrp.ltk.generated.enumerations.GetReaderCapabilitiesRequestedData
import org.llrp.ltk.generated.enumerations.KeepaliveTriggerType
import org.llrp.ltk.generated.enumerations.ROSpecState
import org.llrp.ltk.generated.enumerations.StatusCode
import org.llrp.ltk.generated.messages.ADD_ACCESSSPEC
import org.llrp.ltk.generated.messages.ADD_ACCESSSPEC_RESPONSE
import org.llrp.ltk.generated.messages.ADD_ROSPEC
import org.llrp.ltk.generated.messages.ADD_ROSPEC_RESPONSE
import org.llrp.ltk.generated.messages.CLOSE_CONNECTION
import org.llrp.ltk.generated.messages.DELETE_ACCESSSPEC
import org.llrp.ltk.generated.messages.DELETE_ROSPEC
import org.llrp.ltk.generated.messages.DELETE_ROSPEC_RESPONSE
import org.llrp.ltk.generated.messages.DISABLE_ROSPEC
import org.llrp.ltk.generated.messages.ENABLE_ACCESSSPEC
import org.llrp.ltk.generated.messages.ENABLE_ROSPEC
import org.llrp.ltk.generated.messages.GET_READER_CAPABILITIES
import org.llrp.ltk.generated.messages.GET_READER_CAPABILITIES_RESPONSE
import org.llrp.ltk.generated.messages.GET_ROSPECS
import org.llrp.ltk.generated.messages.GET_ROSPECS_RESPONSE
import org.llrp.ltk.generated.messages.KEEPALIVE
import org.llrp.ltk.generated.messages.READER_EVENT_NOTIFICATION
import org.llrp.ltk.generated.messages.RO_ACCESS_REPORT
import org.llrp.ltk.generated.messages.SET_READER_CONFIG
import org.llrp.ltk.generated.messages.START_ROSPEC
import org.llrp.ltk.generated.messages.STOP_ROSPEC
import org.llrp.ltk.generated.parameters.C1G2WriteOpSpecResult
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
import java.util.concurrent.TimeoutException

/**
 * LLRP client for the IDX-4000 family. Pure LTK — no vendor extensions.
 *
 * Lifecycle:
 *   connect() → opens TCP, configures reader, adds the ROSpec (disabled),
 *               emits CONNECTED, then IDLE.
 *   startInventory() → enables + starts the ROSpec, emits READING.
 *   stopInventory()  → hard RF-off (STOP + DISABLE, verified via GET_ROSPECS,
 *                      escalating to delete-all), emits IDLE when confirmed.
 *   close()          → hard RF-off + delete all specs, CLOSE_CONNECTION, socket.
 *
 * RO_ACCESS_REPORT batches are forwarded to [sink] as tag events. Duplicate
 * suppression (if requested) is centralised in [ReaderEventSink].
 */
class LlrpClient(
    private val host: String,
    private val port: Int,
    private val antennas: List<AntennaSetting>,
    private val epcFilter: EpcFilterSpec?,
    private val singulation: SingulationSetting?,
    private val sink: ReaderEventSink,
) : LLRPEndpoint {

    private val connector = LLRPConnector(this, host, port)
    @Volatile private var closed = false

    /** The reader accepted the LLRP session (set right after the TCP connect). */
    @Volatile private var sessionOpen = false

    /**
     * Antenna bitmask (bit 0 = antenna 1) derived from the ENABLED antennas.
     *
     * Two distinct "empty" cases:
     *  - No antennas configured at all (empty list) ⇒ 0xFFFF = all antennas
     *    (reader clamps). This is the "unconfigured / use reader default" case.
     *  - Antennas configured but every one DISABLED ⇒ 0 = the caller explicitly
     *    turned everything off; [connect] refuses rather than silently reading
     *    all. Distinguished from the above by [antennas] being non-empty.
     */
    private val antennaMask: Int = run {
        if (antennas.isEmpty()) return@run 0xFFFF
        var mask = 0
        antennas.filter { it.enabled }.forEach { a ->
            if (a.antennaId in 1..16) mask = mask or (1 shl (a.antennaId - 1))
        }
        mask // may be 0 when all configured antennas are disabled — handled at connect
    }

    /**
     * Once ADD_ROSPEC has rejected an AntennaConfiguration, stop sending it for
     * the rest of this connection (fall back to reader-side power) and warn once.
     */
    @Volatile private var antennaConfigRejected = false

    /**
     * Once ADD_ROSPEC has rejected the EPC C1G2Filter, stop sending it (fall
     * back to no reader-side filter; the app-side filter still applies) and
     * warn once.
     */
    @Volatile private var epcFilterRejected = false

    /**
     * Once ADD_ROSPEC has rejected the C1G2SingulationControl, stop sending it
     * (fall back to the reader's own session/target config) and warn once.
     */
    @Volatile private var singulationRejected = false

    /** Reader capabilities captured at connect; needed to rebuild the ROSpec. */
    private var capabilities: CapabilitiesSummary? = null

    /**
     * When a write pass is active, the LTK receive thread ([handleReport]) routes
     * any `C1G2WriteOpSpecResult` it sees into this collector so the executor
     * thread can await it. Null when no write is in progress. Keyed by OpSpecID.
     */
    @Volatile private var writeCollector: WriteResultCollector? = null

    /**
     * During a bulk rewrite ([rewriteEpcWords]) the receive thread routes every
     * tag's `C1G2WriteOpSpecResult` here, keyed by the EPC the tag reported.
     */
    @Volatile private var bulkCollector: BulkWriteCollector? = null

    /**
     * Results of a bulk rewrite, per tag. A tag may report more than once (a
     * failed write is retried on later rounds); a success is never replaced.
     * Each new outcome is streamed via [onResult] for live progress.
     */
    private class BulkWriteCollector(
        private val expected: Set<String>,
        private val onResult: (TagWriteResult) -> Unit,
    ) {
        private val lock = Object()
        private val codes = LinkedHashMap<String, Int>()

        fun offer(epc: String, code: Int, describe: (Int) -> String) {
            val changed = synchronized(lock) {
                val previous = codes[epc]
                if (previous == 0 || previous == code) return@synchronized false
                codes[epc] = code
                if (expected.all { codes[it] == 0 }) lock.notifyAll()
                true
            }
            if (changed) {
                onResult(
                    TagWriteResult(
                        epc, ok = code == 0, code = code,
                        message = if (code == 0) null else describe(code),
                    ),
                )
            }
        }

        /** Wait until every expected tag is rewritten, or [timeoutMs] passes. */
        fun awaitAll(timeoutMs: Long) = synchronized(lock) {
            val deadline = System.nanoTime() + timeoutMs * 1_000_000
            while (!expected.all { codes[it] == 0 }) {
                val remainingMs = (deadline - System.nanoTime()) / 1_000_000
                if (remainingMs <= 0) break
                lock.wait(remainingMs)
            }
        }

        /** One result per expected tag (not seen → [TagWriteResult.CODE_TAG_NOT_SEEN]),
         *  plus any other tag the specs rewrote. */
        fun results(describe: (Int) -> String): List<TagWriteResult> = synchronized(lock) {
            val all = LinkedHashSet<String>().apply { addAll(expected); addAll(codes.keys) }
            all.map { epc ->
                val code = codes[epc]
                when (code) {
                    null -> TagWriteResult(
                        epc, ok = false,
                        code = TagWriteResult.CODE_TAG_NOT_SEEN,
                        message = "Tag not found",
                    )
                    else -> TagWriteResult(
                        epc, ok = code == 0, code = code,
                        message = if (code == 0) null else describe(code),
                    )
                }
            }
        }
    }

    /** Thread-safe rendezvous for one write OpSpec's result. */
    private class WriteResultCollector {
        private val lock = Object()
        @Volatile var resultCode: Int? = null
            private set

        fun offer(code: Int) = synchronized(lock) {
            if (resultCode == null) {
                resultCode = code
                lock.notifyAll()
            }
        }

        /** Wait up to [timeoutMs] for a result; returns the code or null on timeout. */
        fun await(timeoutMs: Long): Int? = synchronized(lock) {
            val deadline = System.nanoTime() + timeoutMs * 1_000_000
            while (resultCode == null) {
                val remainingMs = (deadline - System.nanoTime()) / 1_000_000
                if (remainingMs <= 0) break
                lock.wait(remainingMs)
            }
            resultCode
        }
    }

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
            sessionOpen = true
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

        // Explicit "all antennas disabled" (non-empty config, mask 0): refuse
        // rather than silently reading every antenna. An empty config maps to
        // 0xFFFF (all) and does not hit this.
        if (antennas.isNotEmpty() && antennaMask == 0) {
            try { connector.disconnect() } catch (_: Throwable) {}
            throw IllegalStateException("No antennas enabled — enable at least one antenna in the reader config.")
        }

        val caps = fetchCapabilitiesAndLog()
        capabilities = caps
        configureReader()
        // Kill any ROSpec left running by a prior DIRTY disconnect (app crash,
        // force-stop, Wi-Fi drop) before adding ours. Without this the reader can
        // keep inventorying — antennas energised, LED lit — even though the app
        // shows "not connected"; in NATIVE mode it self-cycles indefinitely. A
        // fresh connect must reset the reader's inventory state.
        clearStaleRoSpec()
        addRoSpec(caps, dutyCycle = null)
        sink.emitStatus(ReaderEventSink.Status.IDLE)
    }

    /**
     * Clear any ROSpec/AccessSpec left by a previous session that never shut
     * down cleanly (app crash, force-stop, Wi-Fi drop). Runs the full
     * [forceRfOff] ladder with delete-all, so any orphan spec — even under an
     * unexpected id — is removed and cannot keep an antenna energised.
     */
    private fun clearStaleRoSpec() {
        val result = forceRfOff(deleteAll = true)
        if (result != RfOffResult.CONFIRMED) {
            Log.w(TAG, "connect: stale-spec cleanup not confirmed ($result)")
        }
    }

    /** Outcome of a [forceRfOff] pass. */
    private enum class RfOffResult {
        /** The reader confirmed no ROSpec is left enabled (or all were deleted). */
        CONFIRMED,

        /** The reader answered, but RF-off could not be confirmed. */
        UNCONFIRMED,

        /** The link is gone (timeout / no session) — nothing could be sent. */
        LINK_DOWN,
    }

    /**
     * Hard RF-off: make sure NO ROSpec is left able to energise an antenna.
     *
     * Why STOP_ROSPEC alone is not enough: every inventory ROSpec we build uses
     * a Periodic start trigger (continuous re-arm / native duty cycle). In the
     * LLRP ROSpec state machine STOP_ROSPEC only moves Active → Inactive, and an
     * Inactive spec is still ENABLED — the next periodic trigger restarts it
     * (~350 ms later) and the RF port LED goes solid amber again. Only
     * DISABLE_ROSPEC (→ Disabled) or DELETE_ROSPEC keeps RF off.
     *
     * Ladder (all sends serialized under [sendLock], so nothing interleaves):
     *  1. invalidate the host duty loop — a tick that wakes up afterwards sees
     *     a stale generation inside [sendLock] and never sends START;
     *  2. STOP + DISABLE our spec (results tolerated: either may legitimately
     *     error when the spec is already stopped/disabled);
     *  3. verify with GET_ROSPECS that every spec on the reader is Disabled;
     *  4. if not verified — a spec is still enabled, the reader can't answer
     *     GET_ROSPECS, or [deleteAll] was requested — escalate to
     *     DELETE_ROSPEC(0) + DELETE_ACCESSSPEC(0) (id 0 = all) and re-verify.
     *
     * Deleting is safe: [startInventory] always rebuilds the ROSpec via
     * [ensureRoSpec]. Bypasses the [closed] check so [close] can use it.
     */
    private fun forceRfOff(
        timeoutMs: Long = TRANSACT_TIMEOUT_MS.toLong(),
        deleteAll: Boolean = false,
    ): RfOffResult {
        cancelDutyLoop()
        return try {
            synchronized(sendLock) {
                rawTransact(STOP_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }, timeoutMs)
                rawTransact(DISABLE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }, timeoutMs)
                if (!deleteAll && allRoSpecsDisabled(timeoutMs) == true) {
                    return@synchronized RfOffResult.CONFIRMED
                }

                if (!deleteAll) Log.w(TAG, "RF-off not confirmed after DISABLE — deleting all specs")
                val deleteResp = rawTransact(
                    DELETE_ROSPEC().apply { roSpecID = UnsignedInteger(ALL_SPECS_ID) },
                    timeoutMs,
                ) as? DELETE_ROSPEC_RESPONSE
                rawTransact(
                    DELETE_ACCESSSPEC().apply { accessSpecID = UnsignedInteger(ALL_SPECS_ID) },
                    timeoutMs,
                )
                val deleted =
                    deleteResp?.getLLRPStatus()?.getStatusCode()?.toInteger() == StatusCode.M_Success
                // Prefer the reader's own view; fall back to the DELETE status
                // when it cannot report its ROSpecs.
                when (allRoSpecsDisabled(timeoutMs)) {
                    true -> RfOffResult.CONFIRMED
                    false -> RfOffResult.UNCONFIRMED
                    null -> if (deleted) RfOffResult.CONFIRMED else RfOffResult.UNCONFIRMED
                }
            }
        } catch (e: TimeoutException) {
            Log.w(TAG, "RF-off: reader did not answer within ${timeoutMs}ms — link down?")
            RfOffResult.LINK_DOWN
        } catch (t: Throwable) {
            Log.w(TAG, "RF-off: send failed: ${t.message}")
            RfOffResult.LINK_DOWN
        }
    }

    /**
     * Ask the reader for its ROSpecs (GET_ROSPECS). True when every spec is
     * Disabled (or none exist), false when one is still enabled (Inactive or
     * Active — an enabled periodic spec re-arms by itself), null when the
     * reader could not answer (error status / unsupported).
     */
    private fun allRoSpecsDisabled(timeoutMs: Long): Boolean? {
        val resp = rawTransact(GET_ROSPECS(), timeoutMs) as? GET_ROSPECS_RESPONSE ?: return null
        val code = resp.getLLRPStatus()?.getStatusCode()?.toInteger()
        if (code != StatusCode.M_Success) {
            Log.w(TAG, "GET_ROSPECS not usable (status=$code) — cannot verify RF-off")
            return null
        }
        val enabled = resp.getROSpecList().orEmpty().filter {
            it.getCurrentState()?.toInteger() != ROSpecState.Disabled
        }
        if (enabled.isNotEmpty()) {
            Log.w(
                TAG,
                "ROSpecs still enabled: " + enabled.joinToString {
                    "id=${it.getROSpecID()} state=${it.getCurrentState()}"
                },
            )
        }
        return enabled.isEmpty()
    }

    /**
     * Abort an in-flight [connect] from another thread. Closing the MINA
     * session unblocks the connector's timeout wait immediately, so a bad host/
     * IP no longer forces the caller to sit through the full connect timeout.
     * Safe to call before, during, or after [connect].
     *
     * Only while still dialling: once the reader has accepted the session the
     * setup is left to finish, and the caller's queued [close] ends it with a
     * proper CLOSE_CONNECTION. Cutting the socket mid-setup leaves the reader
     * holding a dead session that refuses every later connect
     * (`A_Client_Initiated_Connection_Already_Exists`).
     */
    fun cancelConnect() {
        if (sessionOpen) return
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

    /**
     * Stop inventory with a guaranteed RF-off (see [forceRfOff]). Idempotent —
     * safe to call when already stopped. Emits IDLE only when the reader
     * confirmed the antennas are off; otherwise surfaces a non-fatal error so
     * the UI does not claim the reader is idle while it may still transmit.
     */
    fun stopInventory() {
        if (closed) return
        when (val result = forceRfOff()) {
            RfOffResult.CONFIRMED -> sink.emitStatus(ReaderEventSink.Status.IDLE)
            RfOffResult.UNCONFIRMED -> sink.emitError(
                "Reader did not confirm RF off — an antenna may still be transmitting.",
                code = "RF_STOP_UNCONFIRMED",
                fatal = false,
            )
            RfOffResult.LINK_DOWN -> sink.emitError(
                "Reader did not respond to stop ($result) — check the connection.",
                code = "RF_STOP_LINK_DOWN",
                fatal = false,
            )
        }
    }

    private fun enableAndStart() {
        send(ENABLE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
        send(START_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) })
    }

    /**
     * Deactivate tags by writing [hexWord] (one 16-bit word) into EPC-bank word
     * [wordPointer] of each EPC in [epcs] — the post-payment "mark sold" op.
     *
     * MUST be called on the service executor thread (all LLRP sends serialize
     * there). Inventory is paused for the whole pass and a continuous ROSpec is
     * (re)installed + started so AccessSpec OpSpecs execute; it's torn back down
     * and inventory left stopped when done (the caller decides whether/how to
     * resume reading). Per-antenna power comes from the ROSpec's own
     * AntennaConfiguration, so the tag is energised exactly as during inventory.
     *
     * This firmware reports `C1G2WriteOpSpecResult` (unlike reads), so each EPC's
     * outcome is read from that result; a tag that never singulates within the
     * window is reported as [TagWriteResult.CODE_TAG_NOT_SEEN].
     */
    fun writeEpc(
        epcs: List<String>,
        hexWord: String,
        wordPointer: Int,
    ): List<TagWriteResult> {
        if (closed) throw IllegalStateException("Client closed")
        val caps = capabilities ?: throw IllegalStateException("Not connected")
        val results = ArrayList<TagWriteResult>(epcs.size)

        beginWritePass(caps)
        try {
            for (epc in epcs) {
                results += writeOneEpc(epc, hexWord, wordPointer)
            }
        } finally {
            endWritePass(caps)
        }
        return results
    }

    /**
     * Rewrite EPC-bank word [wordPointer] on every tag in the field in ONE
     * inventory pass, in parallel: each [rewrites] entry turns tags whose word
     * equals `match` into `data` (one AccessSpec per entry, no op-count limit).
     *
     * Returns when every [expected] EPC is rewritten or after [windowMs]. Each
     * tag's outcome is also streamed as it happens ([ReaderEventSink.emitWriteResult]).
     * Results cover every expected EPC (unseen → [TagWriteResult.CODE_TAG_NOT_SEEN])
     * plus any other tag the specs matched.
     */
    fun rewriteEpcWords(
        rewrites: List<EpcWordRewrite>,
        wordPointer: Int,
        expected: Set<String>,
        windowMs: Long,
    ): List<TagWriteResult> {
        if (closed) throw IllegalStateException("Client closed")
        val caps = capabilities ?: throw IllegalStateException("Not connected")
        if (rewrites.isEmpty()) return emptyList()

        val collector = BulkWriteCollector(expected) { sink.emitWriteResult(it) }
        val ids = rewrites.indices.map { BULK_ACCESSSPEC_BASE_ID + it }
        beginWritePass(caps)
        bulkCollector = collector
        try {
            rewrites.forEachIndexed { i, rewrite ->
                send(
                    LlrpRoSpecBuilder.buildRewriteAccessSpec(
                        accessSpecId = ids[i],
                        roSpecId = ROSPEC_ID,
                        wordPointer = wordPointer,
                        matchHexWord = rewrite.match,
                        dataHexWord = rewrite.data,
                    ),
                )
                send(ENABLE_ACCESSSPEC().apply { accessSpecID = UnsignedInteger(ids[i]) })
            }
            enableAndStart()
            collector.awaitAll(windowMs)
            try { send(STOP_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        } finally {
            bulkCollector = null
            for (id in ids) {
                try { send(DELETE_ACCESSSPEC().apply { accessSpecID = UnsignedInteger(id) }) } catch (_: Throwable) {}
            }
            endWritePass(caps)
        }
        return collector.results(::writeResultName)
    }

    /**
     * Pause inventory and install a plain continuous ROSpec (no EPC filter —
     * AccessSpecs pick the tags) that reports OpSpec results promptly, so the
     * reader singulates the target tags and runs the ops.
     */
    private fun beginWritePass(caps: CapabilitiesSummary) {
        // Pause inventory: cancel any duty loop and hard-stop the read ROSpec.
        forceRfOff()
        val effectiveMask = if (caps.antennaCount > 0) {
            antennaMask and ((1 shl caps.antennaCount) - 1)
        } else antennaMask
        val powers = if (antennaConfigRejected) emptyList() else antennaPowerPairs(caps)
        try { send(DELETE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        sendAddRoSpec(
            LlrpRoSpecBuilder.continuousInventory(
                roSpecId = ROSPEC_ID,
                antennaMask = effectiveMask,
                antennaPowers = powers,
                epcFilter = null,
                singulation = if (singulationRejected) null else singulation,
                reportOpSpecResults = true,
            ),
        )
        // Report OpSpec results as soon as they occur.
        installAccessReportSpec()
    }

    /**
     * Leave the reader stopped + ROSpec rebuilt to its normal (filtered)
     * inventory shape so a subsequent startInventory() behaves normally. The
     * write ROSpec is periodic too, so a plain STOP would re-arm it.
     */
    private fun endWritePass(caps: CapabilitiesSummary) {
        forceRfOff()
        try { send(DELETE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        try { addRoSpec(caps, dutyCycle = null) } catch (_: Throwable) {}
        sink.emitStatus(ReaderEventSink.Status.IDLE)
    }

    /** Write one EPC via an AccessSpec + C1G2Write, awaiting the OpSpec result. */
    private fun writeOneEpc(
        epc: String,
        hexWord: String,
        wordPointer: Int,
    ): TagWriteResult {
        val collector = WriteResultCollector()
        writeCollector = collector
        try {
            send(
                LlrpRoSpecBuilder.buildWriteAccessSpec(
                    accessSpecId = ACCESSSPEC_ID,
                    roSpecId = ROSPEC_ID,
                    targetEpcHex = epc,
                    wordPointer = wordPointer,
                    dataHexWord = hexWord,
                ),
            )
            send(ENABLE_ACCESSSPEC().apply { accessSpecID = UnsignedInteger(ACCESSSPEC_ID) })
            // Run inventory so the reader singulates the tag and executes the write.
            enableAndStart()
            val code = collector.await(WRITE_WINDOW_MS)
            // Stop this pass's inventory before tearing the AccessSpec down.
            try { send(STOP_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
            return if (code == null) {
                Log.w(TAG, "write $epc: no OpSpec result within ${WRITE_WINDOW_MS}ms")
                TagWriteResult(
                    epc, ok = false,
                    code = TagWriteResult.CODE_TAG_NOT_SEEN,
                    message = "Tag not found",
                )
            } else {
                TagWriteResult(
                    epc, ok = code == 0, code = code,
                    message = if (code == 0) null else writeResultName(code),
                )
            }
        } finally {
            writeCollector = null
            try {
                send(DELETE_ACCESSSPEC().apply { accessSpecID = UnsignedInteger(ACCESSSPEC_ID) })
            } catch (_: Throwable) {}
        }
    }

    private fun writeResultName(code: Int): String = when (code) {
        1 -> "Tag memory overrun"
        2 -> "Tag memory locked"
        3 -> "Insufficient power"
        4 -> "Tag error"
        5 -> "No response from tag"
        6 -> "Reader error"
        else -> "Write failed (code $code)"
    }

    /**
     * SET_READER_CONFIG with an AccessReportSpec so the reader reports OpSpec
     * results promptly during the write pass. Best-effort — a failure here just
     * means results may arrive on the normal RO report cadence instead.
     */
    private fun installAccessReportSpec() {
        try {
            send(LlrpRoSpecBuilder.accessReportConfig())
        } catch (t: Throwable) {
            Log.w(TAG, "AccessReportSpec config warning: ${t.message}")
        }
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
            // Re-check the generation INSIDE sendLock: a stop that ran while
            // this tick waited for the lock has already bumped it, and a late
            // START here would switch RF back on right after the stop.
            synchronized(sendLock) {
                if (isDutyCurrent(gen)) enableAndStart()
            }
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

    /**
     * Hard shutdown: RF off, every spec deleted, LLRP CLOSE_CONNECTION, then
     * the socket. Setting [closed] first rejects new public commands and kills
     * duty ticks; the cleanup itself goes through [rawTransact] (which ignores
     * [closed]) — previously the cleanup used [send], which threw on the
     * just-set flag, so NO stop ever reached the reader and the antenna kept
     * transmitting after disconnect.
     *
     * Uses a short per-message timeout so a dead link can't stall shutdown;
     * the ladder aborts on the first timeout (the next [connect] cleans up via
     * [clearStaleRoSpec]).
     */
    fun close() {
        if (closed) return
        closed = true
        val result = forceRfOff(SHUTDOWN_TRANSACT_TIMEOUT_MS, deleteAll = true)
        if (result != RfOffResult.CONFIRMED) {
            Log.w(TAG, "close: RF-off not confirmed ($result)")
        }
        if (result != RfOffResult.LINK_DOWN) {
            // Graceful LLRP goodbye; the reader answers and drops the session.
            try { rawTransact(CLOSE_CONNECTION(), SHUTDOWN_TRANSACT_TIMEOUT_MS) } catch (_: Throwable) {}
        }
        try { connector.disconnect() } catch (_: Throwable) {}
        sink.emitStatus(ReaderEventSink.Status.OFFLINE)
    }

    // --- setup helpers -----------------------------------------------------

    /**
     * Pulls device + regulatory caps so we know the antenna count. The IDX-4000
     * firmware is known to return empty/error caps (no GeneralDeviceCapabilities,
     * no TransmitPowerLevelTable) — tolerated; we fall back to defaults and map
     * power without the reader's table (see [mapDbmToIndex]).
     *
     * When the reader does NOT report its antenna count, default to
     * [DEFAULT_ANTENNA_COUNT] (the IDX-4000 is a 4-port reader), NOT 1 — a
     * default of 1 was silently clamping the antenna mask in [addRoSpec] down to
     * antenna 1 only, so enabling antennas 2–4 in the UI had no effect.
     */
    private fun fetchCapabilitiesAndLog(): CapabilitiesSummary {
        var antennaCount = DEFAULT_ANTENNA_COUNT

        queryCaps(GetReaderCapabilitiesRequestedData.General_Device_Capabilities)
            ?.getGeneralDeviceCapabilities()?.let { gen ->
                antennaCount = gen.getMaxNumberOfAntennaSupported()?.toInteger()
                    ?: DEFAULT_ANTENNA_COUNT
                Log.i(
                    TAG,
                    "reader: mfr=${gen.getDeviceManufacturerName()?.toInteger()} " +
                        "model=${gen.getModelName()?.toInteger()} " +
                        "fw=${gen.getReaderFirmwareVersion()} antennas=$antennaCount",
                )
            } ?: Log.w(
                TAG,
                "reader did not report GeneralDeviceCapabilities — " +
                    "assuming $DEFAULT_ANTENNA_COUNT antennas",
            )

        // Log the reader's power table if it ever reports one (diagnostic only —
        // the dBm→index mapping does not depend on it).
        val reg: RegulatoryCapabilities? =
            queryCaps(GetReaderCapabilitiesRequestedData.Regulatory_Capabilities)
                ?.getRegulatoryCapabilities()
        val uhf: UHFBandCapabilities? = reg?.getUHFBandCapabilities()
        uhf?.getTransmitPowerLevelTableEntryList()?.takeIf { it.isNotEmpty() }?.let { table ->
            val entries = table.mapNotNull { entry ->
                val idx = entry.getIndex()?.toInteger() ?: return@mapNotNull null
                val cdbm = entry.getTransmitPowerValue()?.toInteger() ?: return@mapNotNull null
                "idx=$idx:${cdbm}cdBm"
            }
            Log.i(TAG, "powerTable: ${entries.joinToString(", ")}")
        } ?: Log.w(TAG, "reader did not report TransmitPowerLevelTable (mapping via 0..$MAX_POWER_INDEX)")

        return CapabilitiesSummary(antennaCount = antennaCount)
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
        val useNativePeriodic = dutyCycle?.mode == DutyCycle.Mode.NATIVE

        // Optional features, each dropped for the rest of the connection once
        // the reader has rejected it. Power, filter and singulation fail
        // independently.
        val powers = if (antennaConfigRejected) emptyList() else antennaPowerPairs(caps)
        val filter = if (epcFilterRejected) null else epcFilter
        val sing = if (singulationRejected) null else singulation

        Log.i(
            TAG,
            "ROSpec: antennaPowers=$powers epcFilter=$filter singulation=$sing " +
                "effMask=0x${effectiveMask.toString(16)} antennaCount=${caps.antennaCount} " +
                "periodic=$useNativePeriodic",
        )

        fun build(
            p: List<Pair<Int, Int>>,
            f: EpcFilterSpec?,
            s: SingulationSetting?,
        ) = if (useNativePeriodic) {
            LlrpRoSpecBuilder.periodicInventory(
                roSpecId = ROSPEC_ID,
                antennaMask = effectiveMask,
                antennaPowers = p,
                readMs = dutyCycle!!.readMs,
                idleMs = dutyCycle.idleMs,
                epcFilter = f,
                singulation = s,
            )
        } else {
            LlrpRoSpecBuilder.continuousInventory(
                roSpecId = ROSPEC_ID,
                antennaMask = effectiveMask,
                antennaPowers = p,
                epcFilter = f,
                singulation = s,
            )
        }

        // Attempt with all requested features; on rejection, drop the optional
        // feature(s) one escalation at a time and retry, warning per drop.
        if (sendAddRoSpec(build(powers, filter, sing)) == StatusCode.M_Success) return

        var retryPowers = powers
        var retryFilter = filter
        var retrySing = sing
        // Drop the EPC filter first (app-side filter is an equivalent fallback),
        // then per-antenna power (reader-side power is the fallback), then the
        // Gen2 session/target control (reader's own config is the fallback).
        if (retryFilter != null) {
            warnFeatureRejected(
                "reader-side EPC filter",
                "app-side filtering still applies",
                "RF_FILTER_REJECTED",
            )
            epcFilterRejected = true
            retryFilter = null
            if (retryAddRoSpec(build(retryPowers, retryFilter, retrySing))) return
        }
        if (retryPowers.isNotEmpty()) {
            warnFeatureRejected(
                "per-antenna power",
                "using the reader's own configured power",
                "RF_POWER_REJECTED",
            )
            antennaConfigRejected = true
            retryPowers = emptyList()
            if (retryAddRoSpec(build(retryPowers, retryFilter, retrySing))) return
        }
        if (retrySing != null) {
            warnFeatureRejected(
                "Gen2 session/target control",
                "using the reader's own session config",
                "RF_SINGULATION_REJECTED",
            )
            singulationRejected = true
            retrySing = null
            if (retryAddRoSpec(build(retryPowers, retryFilter, retrySing))) return
        }
        throw IllegalStateException("ADD_ROSPEC failed after fallbacks")
    }

    private fun warnFeatureRejected(feature: String, fallback: String, code: String) {
        Log.w(TAG, "ADD_ROSPEC rejected $feature — retrying without it ($fallback).")
        sink.emitError(
            "Reader rejected $feature; $fallback.",
            code = code,
            fatal = false,
        )
    }

    /** Delete the failed spec (best-effort) then re-send; true on M_Success. */
    private fun retryAddRoSpec(spec: org.llrp.ltk.generated.parameters.ROSpec): Boolean {
        try { send(DELETE_ROSPEC().apply { roSpecID = UnsignedInteger(ROSPEC_ID) }) } catch (_: Throwable) {}
        return sendAddRoSpec(spec) == StatusCode.M_Success
    }

    /** Send an ADD_ROSPEC and return the LLRP status code (or -1 on no response). */
    private fun sendAddRoSpec(spec: org.llrp.ltk.generated.parameters.ROSpec): Int {
        val req = ADD_ROSPEC().apply { setROSpec(spec) }
        val resp = send(req) as? ADD_ROSPEC_RESPONSE
        val llrpStatus = resp?.getLLRPStatus()
        val statusInt = llrpStatus?.getStatusCode()?.toInteger() ?: -1
        if (statusInt != StatusCode.M_Success && llrpStatus != null) {
            Log.w(TAG, "ADD_ROSPEC status: ${describeLlrpStatus(llrpStatus)}")
        }
        return statusInt
    }

    /**
     * Build (antennaId → powerIndex) pairs for enabled antennas that requested a
     * power. Returns empty when no antenna requested power (⇒ reader-side power).
     */
    private fun antennaPowerPairs(caps: CapabilitiesSummary): List<Pair<Int, Int>> {
        return antennas
            .filter { it.enabled && it.powerDbm != null }
            .filter { caps.antennaCount <= 0 || it.antennaId in 1..caps.antennaCount }
            .map { it.antennaId to mapDbmToIndex(it.powerDbm!!) }
    }

    /**
     * Map a requested dBm to a TransmitPower table index.
     *
     * The IDX-4000 does NOT report its TransmitPowerLevelTable, so we can't map
     * from the reader's own table. Instead we map linearly across the reader's
     * documented power span ([MIN_POWER_DBM]..[MAX_POWER_DBM]) onto the
     * empirically-verified valid index range 0..[MAX_POWER_INDEX] (see
     * tools/llrp-probe). The reader clamps further if needed.
     */
    private fun mapDbmToIndex(dbm: Double): Int {
        val clampedDbm = dbm.coerceIn(MIN_POWER_DBM, MAX_POWER_DBM)
        val fraction = (clampedDbm - MIN_POWER_DBM) / (MAX_POWER_DBM - MIN_POWER_DBM)
        val index = Math.round(fraction * MAX_POWER_INDEX).toInt()
        return index.coerceIn(0, MAX_POWER_INDEX)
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
        return rawTransact(msg, TRANSACT_TIMEOUT_MS.toLong())
    }

    /**
     * Transact WITHOUT the [closed] check — only for the RF-off / shutdown path,
     * which must still reach the reader while [close] is tearing down. Throws
     * [TimeoutException] when the reader doesn't answer in [timeoutMs].
     */
    private fun rawTransact(msg: LLRPMessage, timeoutMs: Long): LLRPMessage? =
        synchronized(sendLock) { connector.transact(msg, timeoutMs) }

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
        // During a write pass, harvest any C1G2WriteOpSpecResult and hand it to the
        // waiting executor thread. This firmware reports write (but not read)
        // OpSpec results, so this is how a write's success/failure is observed.
        writeCollector?.let { collector ->
            for (data in tags) {
                val opResults = data.getAccessCommandOpSpecResultList() ?: continue
                for (res in opResults) {
                    if (res is C1G2WriteOpSpecResult) {
                        collector.offer(res.getResult().toInteger())
                    }
                }
            }
        }
        bulkCollector?.let { collector ->
            for (data in tags) {
                val opResults = data.getAccessCommandOpSpecResultList() ?: continue
                val epc = toTagMap(data)?.get("epc") as? String ?: continue
                for (res in opResults) {
                    if (res is C1G2WriteOpSpecResult) {
                        collector.offer(epc, res.getResult().toInteger(), ::writeResultName)
                    }
                }
            }
        }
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
        val antennaCount: Int,
    )

    companion object {
        private const val TAG = "LlrpClient"
        private const val ROSPEC_ID = 1L
        private const val ACCESSSPEC_ID = 100L

        /** First AccessSpec id of a bulk rewrite (one per [EpcWordRewrite]). */
        private const val BULK_ACCESSSPEC_BASE_ID = 200L
        private const val CONNECT_TIMEOUT_MS = 8_000
        private const val TRANSACT_TIMEOUT_MS = 8_000
        private const val KEEPALIVE_MS = 10_000L

        /** LLRP id 0 = "all ROSpecs" / "all AccessSpecs" for DELETE_*. */
        private const val ALL_SPECS_ID = 0L

        // Per-message timeout during close(): a healthy LAN reader answers in
        // milliseconds; a dead link must not stall shutdown for 8 s per message.
        private const val SHUTDOWN_TRANSACT_TIMEOUT_MS = 1_500L

        // Per-EPC window to wait for a write OpSpec result before giving up and
        // marking the tag "not found" (it must singulate within this time).
        private const val WRITE_WINDOW_MS = 2_500L

        // The IDX-4000 has four RF ports (RF1–RF4) but its firmware does not
        // report GeneralDeviceCapabilities, so assume 4 when the reader is
        // silent — assuming 1 clamped the antenna mask down to antenna 1 only.
        private const val DEFAULT_ANTENNA_COUNT = 4

        // dBm→index mapping (reader reports no power table). The IDX platform
        // documents a 0–30 dBm port range; the verified-valid TransmitPower
        // index range is 0..64 (live LLRP probe — see tools/llrp-probe).
        private const val MIN_POWER_DBM = 0.0
        private const val MAX_POWER_DBM = 30.0
        private const val MAX_POWER_INDEX = 64

        private val isoFormatter = object : ThreadLocal<SimpleDateFormat>() {
            override fun initialValue(): SimpleDateFormat {
                return SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }
            }
        }
    }
}
