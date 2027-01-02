package com.example.music_app

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.*
import android.os.*
import android.speech.*
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

class WakeService : Service() {
    companion object {
        var channel: MethodChannel? = null
        var current: WakeService? = null
        private const val ID = 8791
    }
    private val main = Handler(Looper.getMainLooper())
    private var mic: AudioRecord? = null
    private var speech: SpeechRecognizer? = null
    @Volatile private var epoch = 0
    private var running = false
    private var tone: ToneGenerator? = null
    private fun send(kind: String, value: Any? = null) { channel?.invokeMethod(kind, value) }
    override fun onBind(i: Intent?) = null
    override fun onStartCommand(i: Intent?, flags: Int, startId: Int): Int {
        if (i?.action == "stop") {
            send("off")
            halt()
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            val id = "khayaal.wake"
            val manager = getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(id, "Hands-free", NotificationManager.IMPORTANCE_LOW))
            }
            val stop = PendingIntent.getService(this, 1, Intent(this, WakeService::class.java).setAction("stop"),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, id) else Notification.Builder(this)
            val note = builder.setSmallIcon(android.R.drawable.ic_btn_speak_now)
                .setContentTitle("Khayaal hands-free")
                .setContentText("Microphone enabled for wake phrases")
                .setOngoing(true).addAction(android.R.drawable.ic_delete, "Stop listening", stop).build()
            if (Build.VERSION.SDK_INT >= 30) startForeground(ID, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            else startForeground(ID, note)
            if (channel == null) { stopSelf(); return START_NOT_STICKY }
            current = this
            running = true
            if (mic == null && speech == null) arm()
        } catch (_: Exception) { fail() }
        return START_NOT_STICKY
    }
    private fun fail() {
        send("failed")
        halt()
        stopSelf()
    }
    fun halt() {
        running = false
        suspendMic()
        if (current === this) current = null
    }
    fun suspendMic() {
        epoch++
        val old = mic
        mic = null
        runCatching { old?.stop() }
        old?.release()
        val rec = speech
        speech = null
        runCatching { rec?.cancel() }
        rec?.destroy()
        tone?.release()
        tone = null
    }
    fun arm(): Boolean {
        if (!running) return false
        if (mic != null) return true
        suspendMic()
        val tag = epoch
        try {
            val min = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            require(min > 0)
            val recorder = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, 16000,
                AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(min, 16000))
            mic = recorder
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            val pending = AtomicBoolean(false)
            Thread({
                try {
                    val buf = ByteArray(3200)
                    var used = 0
                    while (epoch == tag) {
                        val n = recorder.read(buf, used, buf.size-used)
                        if (n <= 0) throw IllegalStateException()
                        used += n
                        if (used != buf.size) continue
                        used = 0
                        if (!pending.compareAndSet(false,true)) continue
                        val data = buf.copyOf()
                        main.post {
                            pending.set(false)
                            if (tag == epoch) send("pcm", data)
                        }
                    }
                } catch (_: Exception) { main.post { if (tag == epoch) fail() } }
            }, "khayaal-wake").start()
            return true
        } catch (_: Exception) { fail(); return false }
    }
    fun command(): Boolean {
        if (!running || Build.VERSION.SDK_INT < 31 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(this)) return false
        suspendMic()
        val tag = epoch
        fun finish(words: String?) {
            if (tag != epoch) return
            suspendMic()
            send("words", words ?: "")
            val next = epoch
            main.postDelayed({ if (running && next == epoch) arm() }, 3000)
        }
        try {
            val rec = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
            speech = rec
            rec.setRecognitionListener(object: RecognitionListener {
                override fun onReadyForSpeech(b: Bundle?) {
                    if (tag == epoch) runCatching {
                        tone = ToneGenerator(AudioManager.STREAM_MUSIC, 40)
                        tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 100)
                    }
                }
                override fun onResults(b: Bundle?) = finish(b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull())
                override fun onError(error: Int) = finish(null)
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(v: Float) {}
                override fun onBufferReceived(bytes: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(b: Bundle?) {}
                override fun onEvent(event: Int, b: Bundle?) {}
            })
            rec.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1))
            main.postDelayed({ finish(null) }, 10000)
            return true
        } catch (_: Exception) { suspendMic(); arm(); return false }
    }
    override fun onDestroy() {
        halt()
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
