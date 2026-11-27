package org.chatalorie.chatalorie

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val microphoneRequest = 0x43A1
    private lateinit var voiceChannel: MethodChannel
    private var session: Int? = null
    private var locale = "zh-CN"
    private var recognizer: SpeechRecognizer? = null
    private var recorder: AudioRecord? = null
    private var useOfflineCapture = false
    private var permissionPending = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        voiceChannel = MethodChannel(messenger, "chatalorie/chat_voice")
        voiceChannel.setMethodCallHandler { call, reply ->
            val id = call.argument<Int>("session")
            if (id == null) {
                reply.error("unavailable", null, null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "start", "startOffline" -> {
                    closeSession()
                    session = id
                    useOfflineCapture = call.method == "startOffline"
                    locale = call.argument<String>("locale") ?: "zh-CN"
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                        startWithMicrophone(id)
                    } else if (!permissionPending) {
                        permissionPending = true
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), microphoneRequest)
                    }
                }
                "cancel" -> if (session == id) closeSession()
                "finish" -> if (session == id) recognizer?.stopListening()
                else -> {
                    reply.notImplemented()
                    return@setMethodCallHandler
                }
            }
            reply.success(null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != microphoneRequest) return
        permissionPending = false
        val id = session ?: return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            startWithMicrophone(id)
        } else {
            complete(id, if (useOfflineCapture) "offlineError" else "error", "code" to "permission")
        }
    }

    private fun startWithMicrophone(id: Int) {
        if (useOfflineCapture) startOfflineCapture(id)
        else startRecognition(id, preferOnDevice = true)
    }

    private fun startOfflineCapture(id: Int) {
        val sampleRate = 16000
        val channel = AudioFormat.CHANNEL_IN_MONO
        val format = AudioFormat.ENCODING_PCM_16BIT
        val minimum = AudioRecord.getMinBufferSize(sampleRate, channel, format)
        if (minimum <= 0) {
            complete(id, "offlineError", "code" to "offlineUnavailable")
            return
        }
        var opening: AudioRecord? = null
        try {
            val capture = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, sampleRate,
                channel, format, maxOf(minimum * 2, 2048))
            opening = capture
            capture.startRecording()
            check(capture.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            recorder = capture
            emit(id, "offlineReady")
            Thread({
                val buffer = ByteArray(1024)
                try {
                    while (capture.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                        val count = capture.read(buffer, 0, buffer.size)
                        if (count <= 0) break
                        val pcm = buffer.copyOf(count)
                        runOnUiThread {
                            if (recorder === capture) emit(id, "audio", "pcm" to pcm)
                        }
                    }
                } finally {
                    runOnUiThread {
                        if (recorder === capture) {
                            recorder = null
                            complete(id, "offlineError", "code" to "offlineUnavailable")
                        }
                        capture.release()
                    }
                }
            }, "Chatalorie voice capture").start()
        } catch (error: RuntimeException) {
            recorder = null
            opening?.release()
            complete(id, "offlineError", "code" to
                if (error is SecurityException) "permission" else "offlineUnavailable")
        }
    }

    private fun startRecognition(id: Int, preferOnDevice: Boolean) {
        val onDevice = preferOnDevice && Build.VERSION.SDK_INT >= 31 &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
        if (!onDevice && !SpeechRecognizer.isRecognitionAvailable(this)) {
            complete(id, "error", "code" to "unavailable")
            return
        }
        try {
            val engine = if (onDevice && Build.VERSION.SDK_INT >= 31) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
            } else {
                SpeechRecognizer.createSpeechRecognizer(this)
            }
            recognizer = engine
            engine.setRecognitionListener(object : RecognitionListener {
                private var hasSpeech = false
                private fun current() = session == id && recognizer === engine

                override fun onReadyForSpeech(params: Bundle?) {
                    if (current()) emit(id, "ready")
                }

                override fun onBeginningOfSpeech() {
                    hasSpeech = true
                    if (current()) emit(id, "speech")
                }

                override fun onRmsChanged(rmsdB: Float) {
                    if (current() && rmsdB.isFinite()) {
                        emit(id, "level", "level" to ((rmsdB - 1) / 10).coerceIn(0f, 1f).toDouble())
                    }
                }

                override fun onEndOfSpeech() {
                    if (current()) emit(id, "processing")
                }

                override fun onResults(results: Bundle?) {
                    if (current()) complete(id, "result", "text" to firstResult(results))
                }

                override fun onPartialResults(partialResults: Bundle?) {
                    if (current()) emit(id, "partial", "text" to firstResult(partialResults))
                }

                override fun onError(error: Int) {
                    if (!current()) return
                    val code = when (error) {
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permission"
                        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "noSpeech"
                        else -> "unavailable"
                    }
                    // Some devices ship the on-device service without the requested language.
                    if (onDevice && !hasSpeech && code == "unavailable") {
                        releaseRecognizer()
                        startRecognition(id, preferOnDevice = false)
                    } else {
                        complete(id, "error", "code" to code)
                    }
                }

                override fun onBufferReceived(buffer: ByteArray?) = Unit
                override fun onEvent(eventType: Int, params: Bundle?) = Unit
            })
            engine.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            })
        } catch (_: SecurityException) {
            complete(id, "error", "code" to "permission")
        } catch (_: RuntimeException) {
            if (onDevice) {
                releaseRecognizer()
                startRecognition(id, preferOnDevice = false)
            } else {
                complete(id, "error", "code" to "unavailable")
            }
        }
    }

    private fun firstResult(bundle: Bundle?): String =
        bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()

    private fun emit(id: Int, type: String, vararg fields: Pair<String, Any>) {
        if (session == id) voiceChannel.invokeMethod("event", mapOf("session" to id, "type" to type, *fields))
    }

    private fun complete(id: Int, type: String, field: Pair<String, Any>) {
        emit(id, type, field)
        if (session == id) closeSession()
    }

    private fun closeSession() {
        session = null
        releaseRecognizer()
        val capture = recorder
        recorder = null
        if (capture != null) runCatching { capture.stop() }
    }

    private fun releaseRecognizer() {
        val engine = recognizer
        recognizer = null
        engine?.destroy()
    }

    override fun onDestroy() {
        closeSession()
        super.onDestroy()
    }
}
