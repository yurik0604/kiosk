package com.example.kiosk.kiosk.rfid.vendors.sensormatic

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Binder
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import com.example.kiosk.kiosk.rfid.DutyCycle
import com.example.kiosk.kiosk.rfid.EpcWordRewrite
import com.example.kiosk.kiosk.rfid.ReaderEventSink
import com.example.kiosk.kiosk.rfid.TagWriteResult
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Holds the LLRP socket + LTK client across Activity recreation. The Service
 * is bound by `SensormaticIdx4000Driver`; commands flow through the binder.
 *
 * Why a foreground service rather than a plain coroutine:
 *  - the kiosk app is the only user-facing app on the device but Android can
 *    still freeze background sockets,
 *  - LLRP keepalives must keep flowing or the reader will tear down the session,
 *  - we want to survive transient Activity recreation without dropping the
 *    inventory stream.
 */
class LlrpForegroundService : Service() {

    private val executor = Executors.newSingleThreadExecutor()
    private var client: LlrpClient? = null

    // The client for the CURRENT connect attempt. Held in a @Volatile field —
    // separate from [client], which is only set on a *successful* connect — so
    // that cancelConnect() can reach and abort an in-flight attempt from the
    // binder thread while the executor thread is blocked inside connect().
    @Volatile
    private var connectingClient: LlrpClient? = null

    @Volatile
    private var sink: ReaderEventSink? = null

    inner class LocalBinder : Binder() {
        fun attach(s: ReaderEventSink) { sink = s }
        fun detach(s: ReaderEventSink) {
            if (sink === s) sink = null
        }
        fun connect(config: Map<String, Any?>) = this@LlrpForegroundService.handleConnect(config)
        fun disconnect() = this@LlrpForegroundService.handleDisconnect()
        fun cancelConnect() = this@LlrpForegroundService.handleCancelConnect()
        fun startInventory(dutyCycle: DutyCycle?) =
            this@LlrpForegroundService.handleStart(dutyCycle)
        fun stopInventory() = this@LlrpForegroundService.handleStop()
        fun writeEpc(
            epcs: List<String>,
            hexWord: String,
            wordPointer: Int,
            onDone: (List<TagWriteResult>) -> Unit,
        ) = this@LlrpForegroundService.handleWrite(epcs, hexWord, wordPointer, onDone)
        fun rewriteEpcWords(
            rewrites: List<EpcWordRewrite>,
            wordPointer: Int,
            expected: Set<String>,
            windowMs: Long,
            onDone: (List<TagWriteResult>) -> Unit,
        ) = this@LlrpForegroundService.handleRewrite(
            rewrites, wordPointer, expected, windowMs, onDone,
        )
    }

    private val binder = LocalBinder()

    override fun onCreate() {
        super.onCreate()
        ensureChannel(this)
        val notif = buildNotification("Idle")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIF_ID,
                notif,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }

    override fun onBind(intent: Intent?): IBinder = binder

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_STICKY
    }

    /**
     * The kiosk task was swiped away / cleared. Nobody is left to consume
     * reads, and this START_STICKY service would otherwise keep the LLRP
     * session — and possibly a running ROSpec (RF on) — alive. Shut down.
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.i(TAG, "Task removed — turning RF off and stopping the service")
        shutdownClient()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        shutdownClient()
        executor.shutdown()
        // Bounded wait so the RF-off/close ladder actually reaches the reader
        // before the process can be reaped. A healthy link finishes in
        // milliseconds; a dead one aborts on the first short shutdown timeout.
        try {
            if (!executor.awaitTermination(SHUTDOWN_WAIT_MS, TimeUnit.MILLISECONDS)) {
                Log.w(TAG, "RF-off on destroy did not finish within ${SHUTDOWN_WAIT_MS}ms")
            }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        super.onDestroy()
    }

    /** Abort any in-flight connect and hard-close the client (RF off). Idempotent. */
    private fun shutdownClient() {
        connectingClient?.cancelConnect()
        if (executor.isShutdown) return
        executor.execute {
            try { client?.close() } catch (t: Throwable) { Log.w(TAG, "close: $t") }
            client = null
        }
    }

    private fun handleConnect(config: Map<String, Any?>) {
        executor.execute {
            try {
                client?.close()
                val host = (config["host"] as? String).orEmpty()
                if (host.isBlank()) {
                    sink?.emitError("host is empty", code = "INVALID_CONFIG", fatal = true)
                    return@execute
                }
                val port = (config["port"] as? Number)?.toInt() ?: 5084
                val antennas = AntennaSetting.parseList(config["antennas"])
                val epcFilter = EpcFilterSpec.parseFrom(config["epcFilter"])
                val singulation = SingulationSetting.parseFrom(config["singulation"])
                val preventDuplicates = (config["preventDuplicates"] as? Boolean) ?: true

                val s = requireNotNull(sink) { "EventSink not attached" }
                s.setPreventDuplicates(preventDuplicates)
                s.emitStatus(ReaderEventSink.Status.CONNECTING)
                updateNotification("Connecting to $host:$port")
                val c = LlrpClient(
                    host = host,
                    port = port,
                    antennas = antennas,
                    epcFilter = epcFilter,
                    singulation = singulation,
                    sink = s,
                )
                // Publish BEFORE the blocking connect so cancelConnect() can
                // reach it while this thread is parked inside connect().
                connectingClient = c
                c.connect()
                client = c
                connectingClient = null
                updateNotification("Connected to $host")
            } catch (t: LlrpClient.CancelledException) {
                // User aborted the attempt — not an error.
                Log.i(TAG, "LLRP connect cancelled by user")
                connectingClient = null
                sink?.emitStatus(ReaderEventSink.Status.DISCONNECTED)
                updateNotification("Cancelled")
            } catch (t: Throwable) {
                Log.e(TAG, "LLRP connect failed", t)
                // The socket may be open (failure after TCP connect, e.g. during
                // ROSpec setup): hard-close so no half-configured session or spec
                // is left behind on the reader.
                try { connectingClient?.close() } catch (_: Throwable) {}
                connectingClient = null
                sink?.emitError(t.message ?: t.toString(), code = "CONNECT_FAILED", fatal = true)
                updateNotification("Connect failed")
            }
        }
    }

    /**
     * Abort an in-flight connect. Runs the abort DIRECTLY on the binder thread
     * (not the single-thread executor, which is blocked inside connect()) so it
     * takes effect immediately instead of waiting out the connect timeout.
     */
    private fun handleCancelConnect() {
        connectingClient?.cancelConnect()
    }

    private fun handleDisconnect() {
        // Abort any in-flight attempt first, off the (possibly blocked) executor.
        connectingClient?.cancelConnect()
        executor.execute {
            try {
                client?.close()
            } catch (t: Throwable) {
                Log.w(TAG, "Disconnect: $t")
            } finally {
                client = null
                connectingClient = null
                sink?.emitStatus(ReaderEventSink.Status.DISCONNECTED)
                updateNotification("Disconnected")
            }
        }
    }

    private fun handleStart(dutyCycle: DutyCycle?) {
        executor.execute {
            try {
                client?.startInventory(dutyCycle)
                    ?: throw IllegalStateException("Not connected")
                val label = if (dutyCycle != null) {
                    "Reading (${dutyCycle.readMs}ms / ${dutyCycle.idleMs}ms)"
                } else {
                    "Reading"
                }
                updateNotification(label)
            } catch (t: Throwable) {
                Log.e(TAG, "Start inventory failed", t)
                sink?.emitError(t.message ?: t.toString(), code = "START_FAILED")
            }
        }
    }

    private fun handleStop() {
        executor.execute {
            try {
                client?.stopInventory()
                updateNotification("Connected")
            } catch (t: Throwable) {
                Log.w(TAG, "Stop inventory: $t")
                sink?.emitError(t.message ?: t.toString(), code = "STOP_FAILED")
            }
        }
    }

    /**
     * Run the post-payment tag-write pass on the LLRP executor thread (so it
     * serializes with inventory sends), then deliver the per-EPC results via
     * [onDone]. The client pauses inventory internally and resumes it after.
     */
    private fun handleWrite(
        epcs: List<String>,
        hexWord: String,
        wordPointer: Int,
        onDone: (List<TagWriteResult>) -> Unit,
    ) {
        executor.execute {
            val c = client
            if (c == null) {
                onDone(
                    epcs.map {
                        TagWriteResult(
                            it, ok = false,
                            code = TagWriteResult.CODE_NOT_CONNECTED,
                            message = "Reader not connected",
                        )
                    },
                )
                return@execute
            }
            updateNotification("Deactivating ${epcs.size} tag(s)")
            val results = try {
                c.writeEpc(epcs, hexWord, wordPointer)
            } catch (t: Throwable) {
                Log.e(TAG, "writeEpc failed", t)
                epcs.map {
                    TagWriteResult(it, ok = false, message = t.message ?: t.toString())
                }
            }
            updateNotification("Connected")
            onDone(results)
        }
    }

    private fun handleRewrite(
        rewrites: List<EpcWordRewrite>,
        wordPointer: Int,
        expected: Set<String>,
        windowMs: Long,
        onDone: (List<TagWriteResult>) -> Unit,
    ) {
        executor.execute {
            val c = client
            if (c == null) {
                onDone(
                    expected.map {
                        TagWriteResult(
                            it, ok = false,
                            code = TagWriteResult.CODE_NOT_CONNECTED,
                            message = "Reader not connected",
                        )
                    },
                )
                return@execute
            }
            updateNotification("Restoring ${expected.size} tag(s)")
            val results = try {
                c.rewriteEpcWords(rewrites, wordPointer, expected, windowMs)
            } catch (t: Throwable) {
                Log.e(TAG, "rewriteEpcWords failed", t)
                expected.map {
                    TagWriteResult(it, ok = false, message = t.message ?: t.toString())
                }
            }
            updateNotification("Connected")
            onDone(results)
        }
    }

    private fun updateNotification(state: String) {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIF_ID, buildNotification(state))
    }

    private fun buildNotification(state: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("RFID Reader")
            .setContentText(state)
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    companion object {
        private const val TAG = "LlrpService"
        private const val CHANNEL_ID = "rfid_reader"
        private const val NOTIF_ID = 0xF1D

        // Upper bound on how long onDestroy waits for the RF-off ladder.
        private const val SHUTDOWN_WAIT_MS = 2_500L

        private fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) != null) return
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "RFID Reader",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Keeps the LLRP connection to the RFID reader alive"
                    setShowBadge(false)
                }
            )
        }
    }
}
