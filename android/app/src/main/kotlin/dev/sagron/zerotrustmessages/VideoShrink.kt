package dev.sagron.zerotrustmessages

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.AudioEncoderSettings
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.File

/**
 * Makes a video small enough to send: a smaller picture and fewer bits a
 * second, worked out from how long the video is and how many bytes it
 * may weigh. The phone's own video encoder does the work; nothing leaves
 * the phone.
 *
 * A picture message takes a few hundred kilobytes, so only a short clip
 * fits one, and it looks rough. Private chat takes far more.
 */
object VideoShrink {
    /** Bits a second for the sound. */
    private const val SOUND_BITS = 24_000

    /** Fewer bits a second than this and the picture isn't worth sending. */
    private const val LEAST_PICTURE_BITS = 56_000

    /** More than this adds weight a phone screen doesn't show. */
    private const val MOST_PICTURE_BITS = 2_500_000

    /** Part of the file that the video itself can use; the rest is the file's own bookkeeping. */
    private const val USABLE = 0.88

    private const val GIVE_UP_MS = 4 * 60 * 1000L

    /** How it ended: the smaller video, or why there is none. */
    class Outcome(val file: File?, val tooLong: Boolean)

    /** How many seconds of video fit [limit] bytes at the lowest quality worth sending. */
    fun longest(limit: Int): Int =
        (limit * 8.0 * USABLE / (SOUND_BITS + LEAST_PICTURE_BITS)).toInt()

    /**
     * Makes [picked] into an MP4 of at most [limit] bytes. Call it on the
     * main thread; [done] is called there too, once: with the file (the
     * caller removes it), or with `tooLong` when the video can't fit
     * however small, or with neither when the phone couldn't do it.
     */
    @OptIn(UnstableApi::class)
    fun shrink(context: Context, picked: Uri, limit: Int, done: (Outcome) -> Unit) {
        val app = context.applicationContext
        val (millis, height) = measure(app, picked)
        if (millis <= 0L) {
            done(Outcome(null, false))
            return
        }
        val seconds = millis / 1000.0
        val picture = (limit * 8.0 * USABLE / seconds).toInt() - SOUND_BITS
        if (picture < LEAST_PICTURE_BITS) {
            done(Outcome(null, true))
            return
        }
        val bits = minOf(picture, MOST_PICTURE_BITS)
        val wanted = when {
            bits < 150_000 -> 144
            bits < 400_000 -> 240
            bits < 900_000 -> 360
            bits < 1_800_000 -> 480
            else -> 720
        }
        // Never bigger than it was, and an even number, as encoders want.
        val lines = (if (height in 1 until wanted) height else wanted) / 2 * 2
        val out = MmsFiles.fresh(app, "video")
        val handler = Handler(Looper.getMainLooper())
        var over = false
        var transformer: Transformer? = null
        fun end(outcome: Outcome) {
            if (over) return
            over = true
            handler.removeCallbacksAndMessages(null)
            if (outcome.file == null) out.delete()
            done(outcome)
        }
        try {
            val item = EditedMediaItem.Builder(MediaItem.fromUri(picked))
                .setEffects(Effects(emptyList(), listOf(Presentation.createForHeight(lines))))
                .build()
            val encoders = DefaultEncoderFactory.Builder(app)
                .setRequestedVideoEncoderSettings(
                    VideoEncoderSettings.Builder().setBitrate(bits).build()
                )
                .setRequestedAudioEncoderSettings(
                    AudioEncoderSettings.Builder().setBitrate(SOUND_BITS).build()
                )
                .build()
            val made = Transformer.Builder(app)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(encoders)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        // An encoder can spend more bits than asked for.
                        if (out.length() in 1..limit.toLong()) end(Outcome(out, false))
                        else end(Outcome(null, out.length() > limit))
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) {
                        end(Outcome(null, false))
                    }
                })
                .build()
            transformer = made
            handler.postDelayed({
                if (!over) {
                    try { transformer?.cancel() } catch (_: Exception) {}
                    end(Outcome(null, false))
                }
            }, GIVE_UP_MS)
            made.start(item, out.absolutePath)
        } catch (_: Exception) {
            end(Outcome(null, false))
        }
    }

    /** How long the video is (milliseconds) and how many lines tall, 0 when not known. */
    private fun measure(context: Context, picked: Uri): Pair<Long, Int> {
        val reader = MediaMetadataRetriever()
        return try {
            reader.setDataSource(context, picked)
            val millis = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
            val width = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull() ?: 0
            val height = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull() ?: 0
            val turn = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            Pair(millis, if (turn == 90 || turn == 270) width else height)
        } catch (_: Exception) {
            Pair(0L, 0)
        } finally {
            try { reader.release() } catch (_: Exception) {}
        }
    }
}
