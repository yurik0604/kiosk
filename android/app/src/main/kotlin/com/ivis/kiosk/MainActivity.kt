package com.ivis.kiosk

import com.ivis.kiosk.device.DeviceInfoPlugin
import com.ivis.kiosk.device.FeedbackSoundPlugin
import com.ivis.kiosk.payment.synqpay.SynqpayPlugin
import com.ivis.kiosk.rfid.RfidPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        RfidPlugin(applicationContext).attach(flutterEngine)
        DeviceInfoPlugin(applicationContext).attach(flutterEngine)
        FeedbackSoundPlugin().attach(flutterEngine)
        SynqpayPlugin(applicationContext).attach(flutterEngine)
    }
}
