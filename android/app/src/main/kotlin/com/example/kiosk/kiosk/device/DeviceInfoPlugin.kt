package com.example.kiosk.kiosk.device

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Exposes [DeviceInfo] to Dart.
 *
 *  - `kiosk/device_info` (MethodChannel): `getInfo` → the [DeviceInfo.collect]
 *    map. Collected on a background thread (EGL probe, logcat read) and
 *    answered on the main thread.
 *
 * Wired from MainActivity.configureFlutterEngine().
 */
class DeviceInfoPlugin(private val context: Context) {

    private val worker = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun attach(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInfo" -> worker.execute {
                        val info = DeviceInfo.collect(context)
                        mainHandler.post { result.success(info) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    companion object {
        private const val METHOD_CHANNEL = "kiosk/device_info"
    }
}
