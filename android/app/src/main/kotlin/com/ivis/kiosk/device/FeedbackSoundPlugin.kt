package com.ivis.kiosk.device

import android.media.AudioManager
import android.media.ToneGenerator
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Short scanner-style feedback tones for the shopper.
 *
 *  - `kiosk/feedback_sound` (MethodChannel):
 *    - `itemAdded` → one short beep (an item went into the cart).
 *    - `error`     → the "not accepted" tone (e.g. an unknown barcode).
 *
 * Played with the system [ToneGenerator] on the media stream, so no sound files
 * are needed and the tone starts with no decode delay; the kiosk's media volume
 * sets how loud it is. A tone that can't be played (no audio output, the
 * generator couldn't be created) is skipped silently — feedback is never
 * worth failing a scan over.
 *
 * Wired from MainActivity.configureFlutterEngine().
 */
class FeedbackSoundPlugin {

    // Created on first use; one generator serves every tone (a new tone cuts
    // the previous one short, as a scanner does).
    private var toneGenerator: ToneGenerator? = null

    fun attach(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "itemAdded" -> {
                        play(ToneGenerator.TONE_PROP_BEEP, ITEM_ADDED_MS)
                        result.success(null)
                    }
                    "error" -> {
                        play(ToneGenerator.TONE_PROP_NACK, ERROR_MS)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun play(tone: Int, durationMs: Int) {
        try {
            val generator = toneGenerator
                ?: ToneGenerator(AudioManager.STREAM_MUSIC, VOLUME).also { toneGenerator = it }
            generator.startTone(tone, durationMs)
        } catch (e: RuntimeException) {
            // ToneGenerator throws when the audio system can't give it a track.
            Log.w(TAG, "Feedback tone skipped: ${e.message}")
            toneGenerator = null
        }
    }

    companion object {
        private const val TAG = "FeedbackSound"
        private const val METHOD_CHANNEL = "kiosk/feedback_sound"

        /** Share of the media stream's volume (0–100). */
        private const val VOLUME = 80
        private const val ITEM_ADDED_MS = 120
        private const val ERROR_MS = 400
    }
}
