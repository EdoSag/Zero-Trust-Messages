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

    private class Parts(val keys: ChatKeys, val sessions: ChatSessions)

    @Volatile
    private var parts: Parts? = null

    private fun parts(context: Context): Parts =
        parts ?: synchronized(this) {
            parts ?: run {
                val box = SqliteChatKeyBox(context.applicationContext)
                val keys = ChatKeys(box)
                Parts(keys, ChatSessions(keys, box))
            }.also { parts = it }
        }

    /** The one set of chat keys of this phone. */
    fun keys(context: Context): ChatKeys = parts(context).keys

    /** This phone's conversations with other phones. */
    fun sessions(context: Context): ChatSessions = parts(context).sessions

    fun attach(messenger: BinaryMessenger, context: Context) {
        val app = context.applicationContext
        MethodChannel(messenger, NAME).setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val value = handle(parts(app), call)
                    main.post { if (value === Missing) result.notImplemented() else result.success(value) }
                } catch (e: ChatSessions.Problem) {
                    main.post { result.error(e.code, e.message, null) }
                } catch (e: Throwable) {
                    // Also when Signal's library can't be loaded on this phone.
                    main.post { result.error("chat", e.message ?: e.javaClass.simpleName, null) }
                }
            }
        }
    }

    private object Missing

    private fun user(call: MethodCall) = call.argument<String>("user") ?: ""
    private fun device(call: MethodCall) = call.argument<Int>("device") ?: 0
    private fun identityKey(call: MethodCall) = call.argument<String>("identityKey") ?: ""

    private fun handle(parts: Parts, call: MethodCall): Any? = handle(parts.keys, parts.sessions, call)

    private fun handle(keys: ChatKeys, sessions: ChatSessions, call: MethodCall): Any? = when (call.method) {
        "hasSession" -> sessions.hasSession(user(call), device(call))
        "sessionDevices" -> sessions.devices(user(call))
        "startSession" -> {
            sessions.start(
                user(call), device(call), identityKey(call),
                call.argument<Map<String, Any?>>("bundle") ?: emptyMap(),
            )
            null
        }
        "encrypt" -> sessions.encrypt(
            user(call), device(call), identityKey(call),
            call.argument<ByteArray>("plain") ?: ByteArray(0),
        )
        "decrypt" -> sessions.decrypt(
            user(call), device(call), identityKey(call), call.argument<String>("body") ?: "",
            call.argument<Number>("messageId")?.toLong(),
        )
        "forgetOpened" -> {
            sessions.forgetOpened(call.argument<List<Number>>("ids").orEmpty().map { it.toLong() })
            null
        }
        "dropSession" -> {
            sessions.drop(user(call), device(call))
            null
        }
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
