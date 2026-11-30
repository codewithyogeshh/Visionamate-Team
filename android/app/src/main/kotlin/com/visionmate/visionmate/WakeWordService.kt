package com.visionmate.visionmate

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import androidx.core.app.NotificationCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Foreground service that continuously listens for the VisionMate wake word
 * using Android's on-device SpeechRecognizer. When the wake word is detected,
 * it notifies the Flutter layer and brings the app to the foreground.
 */
class WakeWordService : Service(), RecognitionListener {

    private var speechRecognizer: SpeechRecognizer? = null
    private var isListening = false
    private val handler = Handler(Looper.getMainLooper())

    companion object {
        const val CHANNEL_ID = "com.visionmate.visionmate.wake_word"
        const val NOTIFICATION_ID = 1001
        const val METHOD_CHANNEL_NAME = "com.visionmate.visionmate/wake_word"

        // Shared state so the service instance can talk back to Flutter
        @Volatile var flutterEngine: FlutterEngine? = null
        @Volatile var wakeWordPhrase: String = "open visionmate"
        @Volatile var language: String = "en-US"
        @Volatile var methodChannel: MethodChannel? = null

        fun attachEngine(engine: FlutterEngine) {
            flutterEngine = engine
            methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL_NAME)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        speechRecognizer = SpeechRecognizer.createSpeechRecognizer(this)
        speechRecognizer?.setRecognitionListener(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = createNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        startListening()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        stopListening()
        speechRecognizer?.destroy()
        speechRecognizer = null
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "VisionMate Wake Word Detection",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Listens for wake word to activate VisionMate hands-free"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun createNotification(): Notification {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this, 0, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("VisionMate Wake Word Active")
            .setContentText("Say \"$wakeWordPhrase\" to open VisionMate")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()
    }

    private fun startListening() {
        if (isListening || speechRecognizer == null) return

        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 1500L)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 1500L)
        }

        try {
            speechRecognizer?.startListening(intent)
            isListening = true
            methodChannel?.invokeMethod("onListeningStateChanged", true)
            Log.d("WakeWordService", "Started listening for wake word: $wakeWordPhrase")
        } catch (e: Exception) {
            Log.e("WakeWordService", "Error starting speech recognition", e)
            methodChannel?.invokeMethod("onError", "Failed to start listening: ${e.message}")
        }
    }

    private fun stopListening() {
        if (!isListening || speechRecognizer == null) return
        try {
            speechRecognizer?.stopListening()
            isListening = false
            methodChannel?.invokeMethod("onListeningStateChanged", false)
            Log.d("WakeWordService", "Stopped listening for wake word")
        } catch (e: Exception) {
            Log.e("WakeWordService", "Error stopping speech recognition", e)
        }
    }

    private fun restartListening(delayMs: Long = 1500L) {
        handler.postDelayed({
            if (isListening) startListening()
        }, delayMs)
    }

    // RecognitionListener callbacks
    override fun onReadyForSpeech(params: android.os.Bundle?) {
        Log.d("WakeWordService", "Ready for speech")
    }

    override fun onBeginningOfSpeech() {}

    override fun onRmsChanged(rmsdB: Float) {}

    override fun onBufferReceived(buffer: ByteArray?) {}

    override fun onEndOfSpeech() {
        Log.d("WakeWordService", "End of speech")
    }

    override fun onError(error: Int) {
        val errorMessage = when (error) {
            SpeechRecognizer.ERROR_AUDIO -> "Audio recording error"
            SpeechRecognizer.ERROR_CLIENT -> "Client side error"
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Insufficient permissions"
            SpeechRecognizer.ERROR_NETWORK -> "Network error"
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Network timeout"
            SpeechRecognizer.ERROR_NO_MATCH -> "No match"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Recognizer busy"
            SpeechRecognizer.ERROR_SERVER -> "Server error"
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Speech timeout"
            else -> "Unknown error: $error"
        }
        Log.e("WakeWordService", "Speech recognition error: $errorMessage")

        // Restart listening after error (with delay) to keep continuous detection
        if (isListening) {
            if (error != SpeechRecognizer.ERROR_NO_MATCH && error != SpeechRecognizer.ERROR_SPEECH_TIMEOUT) {
                methodChannel?.invokeMethod("onError", errorMessage)
            }
            restartListening(2000L)
        }
    }

    override fun onResults(results: android.os.Bundle?) {
        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        if (matches != null && matches.isNotEmpty()) {
            processResults(matches)
        }
        if (isListening) restartListening(500L)
    }

    override fun onPartialResults(partialResults: android.os.Bundle?) {
        val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        if (matches != null && matches.isNotEmpty()) {
            processResults(matches)
        }
    }

    override fun onEvent(eventType: Int, params: android.os.Bundle?) {}

    private fun processResults(matches: ArrayList<String>) {
        for (match in matches) {
            val lowerMatch = match.lowercase().trim()
            Log.d("WakeWordService", "Recognized: $lowerMatch")

            if (lowerMatch.contains(wakeWordPhrase)) {
                Log.d("WakeWordService", "Wake word detected: $wakeWordPhrase")
                onWakeWordTriggered()
                break
            }
        }
    }

    private fun onWakeWordTriggered() {
        // Notify Flutter layer
        methodChannel?.invokeMethod("onWakeWordDetected", null)

        // Bring the app to the foreground
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("wake_word_triggered", true)
        }
        try {
            startActivity(launchIntent)
        } catch (e: Exception) {
            Log.e("WakeWordService", "Failed to launch activity", e)
        }

        // Pause listening briefly to avoid re-triggering, then resume
        stopListening()
        handler.postDelayed({
            if (isListening) startListening()
        }, 3000L)
    }
}