package com.ivis.kiosk.payment.synqpay

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.synqpay.driver.SynqpayClient
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Bridge between Dart and the official Synqpay Driver (`com.synqpay:sqp-driver-android`),
 * which talks JSON-RPC to a Synqpay payment terminal on the store network over
 * TCP (port 9000) or TLS (port 9443, Synqpay Root CA). Used when the terminal
 * runs Synqpay's TCP transport; its HTTP(S) transport (8000 / 8443) is spoken
 * directly from Dart (`HttpSynqpayTransport`).
 *
 * The driver is only a transport: it frames requests and hands back the
 * responses. All payment logic (which method, what the result means) lives in
 * Dart (`SynqpayPaymentTerminal`), so this class stays a thin pipe.
 *
 *  - `kiosk/synqpay` (MethodChannel)
 *     - `configure {host, tls, apiKey}`: (re)builds the client when a setting
 *       changed, then connects. Idempotent: the same settings only reconnect a
 *       dropped connection (the driver never reconnects on its own).
 *     - `isConnected` → bool
 *     - `request {json}` → the JSON-RPC response string. Fails with
 *       `NOT_SENT` when the driver refused to send (the request never reached
 *       the terminal) and with `CONNECTION_LOST` when the connection dropped
 *       while the response was pending (the terminal may have acted on it).
 *     - `close`: disconnects and releases the native client.
 *  - `kiosk/synqpay/events` (EventChannel): `{type: connection, status}` and
 *    `{type: notification, json}` (transaction progress events).
 *
 * The terminal accepts one TCP client at a time; a new connection closes the
 * previous one, so the kiosk keeps exactly one client (this singleton).
 */
class SynqpayPlugin(private val context: Context) {

    private data class Settings(val host: String, val tls: Boolean, val apiKey: String)

    private val mainHandler = Handler(Looper.getMainLooper())
    private var client: SynqpayClient? = null
    private var settings: Settings? = null
    private var eventSink: EventChannel.EventSink? = null

    /** Requests awaiting a response, so a dropped connection can fail them. */
    private val pending = LinkedHashMap<Long, PendingReply>()
    private val nextToken = AtomicLong()

    fun attach(engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(::onMethodCall)
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            },
        )
        SynqpayClient.setLogCallback { level, message -> log(level, message) }
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "configure" -> {
                    configure(
                        Settings(
                            host = call.argument<String>("host")?.trim().orEmpty()
                                .ifEmpty { throw IllegalArgumentException("host is required") },
                            tls = call.argument<Boolean>("tls") ?: true,
                            apiKey = call.argument<String>("apiKey").orEmpty(),
                        ),
                    )
                    result.success(null)
                }
                "isConnected" -> result.success(client?.isConnected ?: false)
                "request" -> {
                    val json = call.argument<String>("json")
                        ?: throw IllegalArgumentException("json is required")
                    send(json, result)
                }
                "close" -> {
                    release()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: IllegalArgumentException) {
            result.error("BAD_ARGS", e.message, null)
        } catch (e: RuntimeException) {
            Log.e(TAG, "${call.method} failed", e)
            result.error("FAILED", e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun configure(next: Settings) {
        val current = client
        if (current != null && next == settings) {
            if (!current.isConnected) current.connect()
            return
        }
        release()
        val transport = if (next.tls) SynqpayClient.TransportType.SSL else SynqpayClient.TransportType.TCP
        val builder = SynqpayClient.create(transport)
            .setEndpoint(next.host)
            .setApiKey(next.apiKey.ifEmpty { PAIRING_API_KEY })
            .setConnectionStateCallback { status -> onConnectionState(status) }
            .setNotificationCallback { json -> emit(mapOf("type" to "notification", "json" to json)) }
        if (next.tls) builder.setRootCAPath(rootCaFile().absolutePath)
        val built = builder.build()
        client = built
        settings = next
        Log.i(TAG, "Client for ${next.host} (${if (next.tls) "TLS 9443" else "TCP 9000"})")
        built.start()
        built.connect()
    }

    private fun send(json: String, result: MethodChannel.Result) {
        val active = client
        if (active == null) {
            result.error("NOT_SENT", "Synqpay client is not configured", null)
            return
        }
        val token = nextToken.incrementAndGet()
        val reply = PendingReply(result)
        synchronized(pending) { pending[token] = reply }
        val code = active.sendRequest(json) { response ->
            synchronized(pending) { pending.remove(token) }
            mainHandler.post { reply.success(response) }
        }
        if (code != 0) {
            // Refused before sending: the callback never fires, nothing reached
            // the terminal.
            synchronized(pending) { pending.remove(token) }
            reply.error("NOT_SENT", active.getErrorMessage(code), code)
        }
    }

    private fun onConnectionState(status: SynqpayClient.ConnectionStatus) {
        Log.i(TAG, "Connection: $status")
        if (status != SynqpayClient.ConnectionStatus.CONNECTED) failPending(status.name)
        emit(mapOf("type" to "connection", "status" to status.name))
    }

    /** The connection dropped: no response will come for what was sent. */
    private fun failPending(reason: String) {
        val dropped = synchronized(pending) {
            pending.values.toList().also { pending.clear() }
        }
        if (dropped.isEmpty()) return
        mainHandler.post {
            dropped.forEach { it.error("CONNECTION_LOST", "Connection to the terminal lost ($reason)", null) }
        }
    }

    private fun release() {
        val old = client ?: return
        client = null
        settings = null
        failPending("closed")
        try {
            old.disconnect()
            old.stop()
        } finally {
            old.destroy()
        }
    }

    /**
     * The driver reads the CA from a file path, so the PEM bundled as a Flutter
     * asset (shared with the Dart HTTPS transport) is copied out once.
     */
    private fun rootCaFile(): File {
        val file = File(context.noBackupFilesDir, ROOT_CA_FILE)
        if (!file.exists()) {
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(ROOT_CA_ASSET)
            context.assets.open(key).use { input ->
                file.outputStream().use { input.copyTo(it) }
            }
        }
        return file
    }

    private fun emit(event: Map<String, Any?>) {
        mainHandler.post { eventSink?.success(event) }
    }

    private fun log(level: SynqpayClient.LogLevel, message: String) {
        when (level) {
            SynqpayClient.LogLevel.ERROR -> Log.e(TAG, message)
            SynqpayClient.LogLevel.WARNING -> Log.w(TAG, message)
            SynqpayClient.LogLevel.INFO -> Log.i(TAG, message)
            SynqpayClient.LogLevel.DEBUG -> Log.d(TAG, message)
        }
    }

    /** A MethodChannel reply that is answered at most once (response vs. drop race). */
    private class PendingReply(private val result: MethodChannel.Result) {
        private val answered = AtomicBoolean(false)

        fun success(value: Any?) {
            if (answered.compareAndSet(false, true)) result.success(value)
        }

        fun error(code: String, message: String?, details: Any?) {
            if (answered.compareAndSet(false, true)) result.error(code, message, details)
        }
    }

    private companion object {
        const val TAG = "Synqpay"
        const val METHOD_CHANNEL = "kiosk/synqpay"
        const val EVENT_CHANNEL = "kiosk/synqpay/events"
        const val ROOT_CA_FILE = "synqpay_root_ca.pem"
        const val ROOT_CA_ASSET = "assets/certs/synqpay_root_ca.pem"

        /** `pair` / `authenticate` need no key; the link layer wants zeros. */
        const val PAIRING_API_KEY = "00000000"
    }
}
