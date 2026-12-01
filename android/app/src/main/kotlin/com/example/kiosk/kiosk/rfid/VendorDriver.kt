package com.example.kiosk.kiosk.rfid

import android.content.Context

/**
 * Common interface every vendor implementation must satisfy.
 *
 * The plugin holds at most one active driver at a time. Switching readers =
 * dispose the previous driver and create a new one.
 *
 * Drivers MUST NOT touch the EventChannel directly — they emit through
 * [ReaderEventSink], which the plugin marshals back to Dart on the main thread.
 */
interface VendorDriver {
    val vendorId: String

    /** Open the transport and prepare the reader. */
    fun connect(config: Map<String, Any?>)

    /** Close the transport. Should be idempotent. */
    fun disconnect()

    /**
     * Abort an in-flight [connect] attempt. Must take effect promptly (i.e.
     * without waiting out the full connect timeout) and be a no-op if no
     * connect is in progress.
     */
    fun cancelConnect()

    /**
     * Begin inventory (LLRP ENABLE_ROSPEC / SDK start).
     *
     * When [dutyCycle] is non-null, the driver reads for
     * [DutyCycle.readMs] and pauses for [DutyCycle.idleMs], repeating, using
     * the requested [DutyCycle.mode]. Null ⇒ read continuously.
     */
    fun startInventory(dutyCycle: DutyCycle?)

    /** Halt inventory but keep the transport open. */
    fun stopInventory()

    /**
     * Deactivate tags by writing one 16-bit word into each EPC's memory bank
     * (the post-payment "mark sold" op).
     *
     * For every EPC in [epcs] the driver runs a targeted `C1G2Write` OpSpec that
     * overwrites word [wordPointer] with [hexWord] (4 hex chars). Inventory is
     * paused for the duration and resumed afterward. The op is long-running, so
     * the result is delivered via [onDone] (invoked once, off the caller thread)
     * rather than returned. Default: not supported.
     */
    fun writeEpc(
        epcs: List<String>,
        hexWord: String,
        wordPointer: Int,
        onDone: (List<TagWriteResult>) -> Unit,
    ) {
        throw UnsupportedOperationException("$vendorId does not support tag writes")
    }

    /**
     * Rewrite one EPC word on every matching tag in the field in a single,
     * parallel pass (see [EpcWordRewrite]). Waits for every [expected] EPC or
     * [windowMs]; each tag's outcome is also emitted as a `write` event.
     */
    fun rewriteEpcWords(
        rewrites: List<EpcWordRewrite>,
        wordPointer: Int,
        expected: Set<String>,
        windowMs: Long,
        onDone: (List<TagWriteResult>) -> Unit,
    ) {
        throw UnsupportedOperationException("$vendorId does not support tag writes")
    }

    /** Final teardown; instance is unusable after this returns. */
    fun dispose()

    companion object {
        const val VENDOR_SENSORMATIC_IDX4000 = "sensormatic_idx4000"
    }
}

/** Driver factory — pure function from vendor id to a fresh driver. */
fun interface VendorDriverFactory {
    fun create(context: Context, eventSink: ReaderEventSink): VendorDriver
}
