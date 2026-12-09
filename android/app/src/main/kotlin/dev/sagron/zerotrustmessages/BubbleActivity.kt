package dev.sagron.zerotrustmessages

import android.app.Activity
import android.content.Intent
import android.content.res.Configuration
import android.database.ContentObserver
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * A conversation in a bubble: its newest messages and a box to answer, as
 * its notification already shows and offers (Reply). Plain Android views,
 * not the Flutter app: a second copy of the app in the bubble would run
 * private chat and backup a second time. "Open" goes to the full
 * conversation in the app, behind its lock.
 */
class BubbleActivity : Activity() {
    private var threadId = -1L
    private var address = ""
    private lateinit var list: LinearLayout
    private lateinit var scroll: ScrollView
    private var box: EditText? = null
    private val main = Handler(Looper.getMainLooper())
    private val reload = Runnable { load() }
    private val observer = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            main.removeCallbacks(reload)
            main.postDelayed(reload, 250)
        }
    }

    /** This activity, where `this` is a view being built. */
    private val self: BubbleActivity get() = this

    private val dark: Boolean
        get() = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics
    ).toInt()

    private val accent: Int
        get() {
            val tv = TypedValue()
            return if (theme.resolveAttribute(android.R.attr.colorAccent, tv, true)) {
                tv.data
            } else {
                Color.rgb(0x1E, 0x6B, 0xD6)
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        threadId = intent.getLongExtra(MessageNotifications.EXTRA_THREAD, -1L)
        address = intent.getStringExtra(MessageNotifications.EXTRA_ADDRESS) ?: ""
        // Nothing to show, bubbles turned off, or a conversation made
        // private since: its words stay in the app.
        if (threadId < 0 || !Bubbles.isOn(this) || PrivateTexts.isPrivate(this, address)) {
            finish()
            return
        }
        setContentView(layout())
    }

    private fun layout(): View {
        val foreground = if (dark) Color.WHITE else Color.BLACK
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(if (dark) Color.rgb(0x1B, 0x1B, 0x1F) else Color.rgb(0xFA, 0xFA, 0xFC))
        }
        val head = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(8), dp(8), dp(4))
        }
        head.addView(
            TextView(this).apply {
                text = Names.nameFor(this@BubbleActivity, address) ?: address
                setTextColor(foreground)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
                maxLines = 1
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        head.addView(
            Button(this, null, android.R.attr.borderlessButtonStyle).apply {
                text = NativeStrings.get(self, "nativeOpenApp", R.string.open_app)
                setTextColor(accent)
                setOnClickListener { openApp() }
            }
        )
        root.addView(head)
        list = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(4), dp(8), dp(4))
        }
        scroll = ScrollView(this).apply {
            isFillViewport = true
            addView(list)
        }
        root.addView(scroll, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        // A name like "MyBank" can't be answered.
        if (address.any { it.isDigit() } && address.none { it.isLetter() }) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(8), dp(4), dp(4), dp(8))
            }
            val field = EditText(this).apply {
                hint = NativeStrings.get(self, "nativeTextMessage", R.string.text_message)
                setTextColor(foreground)
                inputType = InputType.TYPE_CLASS_TEXT or
                    InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or
                    InputType.TYPE_TEXT_FLAG_MULTI_LINE
                maxLines = 4
                imeOptions = EditorInfo.IME_ACTION_SEND
                background = GradientDrawable().apply {
                    cornerRadius = dp(22).toFloat()
                    setStroke(dp(1), if (dark) Color.rgb(0x5A, 0x5A, 0x62) else Color.rgb(0xC4, 0xC4, 0xCC))
                }
                setPadding(dp(14), dp(10), dp(14), dp(10))
            }
            box = field
            row.addView(field, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            row.addView(
                ImageButton(this, null, android.R.attr.borderlessButtonStyle).apply {
                    setImageResource(android.R.drawable.ic_menu_send)
                    setColorFilter(accent)
                    contentDescription = NativeStrings.get(self, "nativeSend", R.string.send)
                    minimumWidth = dp(48)
                    minimumHeight = dp(48)
                    setOnClickListener { send() }
                }
            )
            root.addView(row)
        }
        return root
    }

    override fun onStart() {
        super.onStart()
        if (threadId < 0) return
        contentResolver.registerContentObserver(Telephony.MmsSms.CONTENT_URI, true, observer)
        load()
    }

    override fun onResume() {
        super.onResume()
        if (threadId < 0) return
        // Seen here: no new notification while the bubble is open, and
        // the conversation counts as read.
        MessageNotifications.visibleThread = threadId
        val app = applicationContext
        val id = threadId
        Thread {
            try {
                SmsStore.markThreadRead(app, id)
            } catch (_: Exception) {
            }
        }.start()
    }

    override fun onPause() {
        if (MessageNotifications.visibleThread == threadId) MessageNotifications.visibleThread = null
        super.onPause()
    }

    override fun onStop() {
        main.removeCallbacks(reload)
        try {
            contentResolver.unregisterContentObserver(observer)
        } catch (_: Exception) {
        }
        super.onStop()
    }

    private fun load() {
        val app = applicationContext
        val id = threadId
        Thread {
            val rows = try {
                SmsStore.messages(app, id, SHOWN, null, group = SmsStore.addressesOf(app, id).size > 1)
            } catch (_: Exception) {
                emptyList()
            }
            runOnUiThread { if (!isFinishing) show(rows.reversed()) }
        }.start()
    }

    private fun show(oldestFirst: List<Map<String, Any?>>) {
        list.removeAllViews()
        val picture = NativeStrings.get(this, "nativePictureMessage", R.string.picture_message)
        for (row in oldestFirst) {
            val mms = row["mms"] == true
            val type = (row["type"] as? Number)?.toInt() ?: 0
            // A text's type and a picture message's box both say 1 for received.
            val mine = type != Telephony.Sms.MESSAGE_TYPE_INBOX
            var words = (row["body"] as? String).orEmpty()
            if (words.isBlank() && mms) words = picture
            if (words.isBlank()) continue
            val bubble = TextView(this).apply {
                text = words
                setTextIsSelectable(true)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
                setTextColor(if (mine) Color.WHITE else if (dark) Color.WHITE else Color.BLACK)
                setPadding(dp(12), dp(8), dp(12), dp(8))
                background = GradientDrawable().apply {
                    cornerRadius = dp(16).toFloat()
                    setColor(
                        if (mine) accent
                        else if (dark) Color.rgb(0x34, 0x34, 0x3A)
                        else Color.rgb(0xE8, 0xE8, 0xEE)
                    )
                }
                maxWidth = (resources.displayMetrics.widthPixels * 0.78).toInt()
            }
            val params = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = if (mine) Gravity.END else Gravity.START
                topMargin = dp(3)
                bottomMargin = dp(3)
            }
            list.addView(bubble, params)
        }
        scroll.post { scroll.fullScroll(View.FOCUS_DOWN) }
    }

    private fun send() {
        val field = box ?: return
        val words = field.text.toString().trim()
        if (words.isEmpty()) return
        field.setText("")
        val app = applicationContext
        val id = threadId
        val to = address
        Thread {
            // From the SIM the conversation is on; in a group, to everyone.
            val sim = SmsStore.lastSimOf(app, id)
            val people = SmsStore.addressesOf(app, id)
            if (people.size > 1) {
                MmsOutgoing.send(app, people, words, null, sim)
            } else {
                SmsSender.send(app, to, words, sim)
            }
        }.start()
    }

    private fun openApp() {
        startActivity(
            Intent(this, MainActivity::class.java)
                .setAction(MainActivity.ACTION_OPEN_THREAD)
                .putExtra(MessageNotifications.EXTRA_THREAD, threadId)
                .putExtra(MessageNotifications.EXTRA_ADDRESS, address)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
    }

    companion object {
        const val ACTION_BUBBLE = "dev.sagron.zerotrustmessages.BUBBLE"
        private const val SHOWN = 40
    }
}
