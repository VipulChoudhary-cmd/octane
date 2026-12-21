package com.example.octane

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.media.AudioAttributes
import android.speech.tts.TextToSpeech
import android.view.WindowManager

class MainActivity : FlutterActivity() {
    private var speech: TextToSpeech? = null
    private var pending: MethodChannel.Result? = null
    private var generation = 0
    private var ready = false
    private var foreground = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "octane/navigation")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialize" -> {
                        releaseSpeech()
                        pending = result
                        val current = generation
                        speech = TextToSpeech(this) { status ->
                            runOnUiThread {
                                if (current != generation) return@runOnUiThread
                                val engine = speech
                                val voice = if (status == TextToSpeech.SUCCESS) engine?.voices
                                    ?.filter { it.locale.language == "en" && !it.isNetworkConnectionRequired &&
                                        !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) }
                                    ?.sortedByDescending { if (it.locale.country == "IN") 1 else 0 }
                                    ?.firstOrNull() else null
                                ready = engine != null && voice != null && engine.setVoice(voice) == TextToSpeech.SUCCESS
                                if (ready) {
                                    engine?.setSpeechRate(0.95f)
                                    engine?.setAudioAttributes(AudioAttributes.Builder()
                                        .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                                }
                                pending?.success(ready)
                                pending = null
                            }
                        }
                    }
                    "speak" -> {
                        val text = call.argument<String>("text")
                        val ok = foreground && ready && text != null && text.length in 1..400 &&
                            speech?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "octane-turn") == TextToSpeech.SUCCESS
                        result.success(ok)
                    }
                    "stop" -> { speech?.stop(); result.success(null) }
                    "shutdown" -> { releaseSpeech(); result.success(null) }
                    "keepAwake" -> {
                        if (foreground && call.argument<Boolean>("enabled") == true)
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun releaseSpeech() {
        generation++
        ready = false
        pending?.success(false)
        pending = null
        speech?.stop()
        speech?.shutdown()
        speech = null
    }

    override fun onResume() { super.onResume(); foreground = true }
    override fun onPause() {
        foreground = false
        speech?.stop()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onPause()
    }
    override fun onDestroy() { releaseSpeech(); super.onDestroy() }
}
