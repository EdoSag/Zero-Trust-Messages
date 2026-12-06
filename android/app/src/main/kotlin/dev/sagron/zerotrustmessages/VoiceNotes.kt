package dev.sagron.zerotrustmessages

import android.content.Context
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import java.io.File

/**
 * Voice notes for private chat: recorded to a file in the app's own cache
 * (AAC in MPEG-4, mono, 48 kbit/s, so 15 minutes stay under 6 MB), handed
 * to the app as bytes, and deleted. Playing writes the opened bytes to the
 * cache for as long as they play. Nothing leaves the phone from here.
 */
object VoiceNotes {
    private var recorder: MediaRecorder? = null
    private var recording: File? = null
    private var startedAt = 0L
    private var player: MediaPlayer? = null
    private var playing: File? = null

    private fun dir(context: Context): File =
        File(context.cacheDir, "voice").apply { mkdirs() }

    /** Starts recording. False when the microphone can't be used. */
    fun start(context: Context): Boolean {
        cancel()
        stopPlaying()
        val file = File(dir(context), "recording.m4a")
        file.delete()
        val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(context) else @Suppress("DEPRECATION") MediaRecorder()
        return try {
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioChannels(1)
            r.setAudioSamplingRate(32000)
            r.setAudioEncodingBitRate(48000)
            r.setMaxDuration(15 * 60 * 1000)
            r.setOutputFile(file.absolutePath)
            r.prepare()
            r.start()
            recorder = r
            recording = file
            startedAt = SystemClock.elapsedRealtime()
            true
        } catch (_: Exception) {
            try { r.release() } catch (_: Exception) {}
            file.delete()
            false
        }
    }

    /** Stops and gives back the recording and its length; null when there is none. */
    fun stop(): Map<String, Any?>? {
        val r = recorder ?: return null
        val file = recording
        val millis = SystemClock.elapsedRealtime() - startedAt
        recorder = null
        recording = null
        val ok = try {
            r.stop()
            true
        } catch (_: Exception) {
            // Stopped too soon to have recorded anything.
            false
        } finally {
            try { r.release() } catch (_: Exception) {}
        }
        if (!ok || file == null || !file.exists()) {
            file?.delete()
            return null
        }
        val bytes = file.readBytes()
        file.delete()
        return mapOf("bytes" to bytes, "millis" to millis.toInt())
    }

    /** Stops recording and throws it away. */
    fun cancel() {
        stop()
    }

    /** Plays [bytes]. Its length in milliseconds, or -1 when it can't be played. */
    fun play(context: Context, bytes: ByteArray): Int {
        stopPlaying()
        val file = File(dir(context), "playing.m4a")
        return try {
            file.writeBytes(bytes)
            val p = MediaPlayer()
            p.setDataSource(file.absolutePath)
            p.setOnCompletionListener { stopPlaying() }
            p.prepare()
            p.start()
            player = p
            playing = file
            p.duration
        } catch (_: Exception) {
            file.delete()
            -1
        }
    }

    fun stopPlaying() {
        val p = player
        player = null
        if (p != null) {
            try { p.stop() } catch (_: Exception) {}
            try { p.release() } catch (_: Exception) {}
        }
        playing?.delete()
        playing = null
    }
}
