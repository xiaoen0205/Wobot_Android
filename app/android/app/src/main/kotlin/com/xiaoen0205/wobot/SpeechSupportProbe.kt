package com.xiaoen0205.wobot

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel

/** Queries model support without recording audio or downloading a model. */
class SpeechSupportProbe(private val context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var pending: MethodChannel.Result? = null
    private var generation = 0

    fun check(locale: String?, result: MethodChannel.Result) {
        if (pending != null || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(mapOf("status" to "unknown"))
            return
        }
        if (!SpeechRecognizer.isOnDeviceRecognitionAvailable(context)) {
            result.success(mapOf("status" to "unavailable"))
            return
        }
        pending = result
        val request = ++generation
        try {
            val probe = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            recognizer = probe
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                if (locale != null) putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
            }
            handler.postDelayed({ finish(mapOf("status" to "unknown"), request) }, 8000)
            probe.checkRecognitionSupport(intent, context.mainExecutor, object : RecognitionSupportCallback {
                override fun onSupportResult(support: RecognitionSupport) = finish(mapOf(
                    "status" to "known",
                    "installed" to support.installedOnDeviceLanguages,
                    "pending" to support.pendingOnDeviceLanguages,
                    "supported" to support.supportedOnDeviceLanguages
                ), request)

                override fun onError(error: Int) = finish(mapOf(
                    "status" to "error", "error" to error
                ), request)
            })
        } catch (e: Exception) {
            finish(mapOf("status" to "unknown"), request)
        }
    }

    private fun finish(report: Map<String, Any>, request: Int) {
        if (request != generation) return
        generation++
        val result = pending
        pending = null
        handler.removeCallbacksAndMessages(null)
        recognizer?.destroy()
        recognizer = null
        result?.success(report)
    }

    fun close() = finish(mapOf("status" to "unknown"), generation)
}
