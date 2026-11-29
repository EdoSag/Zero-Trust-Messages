package dev.sagron.zerotrustmessages.chat

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * The app's side door to this phone's chat keys (`zt_messages/chat`).
 * Only public halves pass through it; the app signs and publishes them.
 * Private chat lives in this folder and `lib/chat/`, apart from texting.
 */
object ChatChannel {
    private const val NAME = "zt_messages/chat"

    // One at a time and off the main thread: making keys takes a moment.
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var keys: ChatKeys? = null

    /** The one set of chat keys of this phone. */
    fun keys(context: Context): ChatKeys =
        keys ?: synchronized(this) {
            keys ?: ChatKeys(SqliteChatKeyBox(context.applicationContext)).also { keys = it }
        }

    fun attach(messenger: BinaryMessenger, context: Context) {
        val app = context.applicationContext
        MethodChannel(messenger, NAME).setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val value = handle(keys(app), call)
                    main.post { if (value === Missing) result.notImplemented() else result.success(value) }
                } catch (e: Throwable) {
                    // Also when Signal's library can't be loaded on this phone.
                    main.post { result.error("chat", e.message ?: e.javaClass.simpleName, null) }
                }
            }
        }
    }

    private object Missing

    private fun handle(keys: ChatKeys, call: MethodCall): Any? = when (call.method) {
        "device" -> keys.device()
        "create" -> keys.create(call.argument<String>("account") ?: "")
        "newDeviceId" -> keys.newDeviceId()
        "rotate" -> keys.rotate()
        "newPreKeys" -> keys.newPreKeys(
            call.argument<Int>("ec") ?: 0,
            call.argument<Int>("kyber") ?: 0,
        )
        "markUploaded" -> {
            keys.markUploaded(
                call.argument<List<Int>>("ec") ?: emptyList(),
                call.argument<List<Int>>("kyber") ?: emptyList(),
            )
            null
        }
        "reset" -> {
            keys.reset()
            null
        }
        else -> Missing
    }
}
