package com.rdcparasite.console

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.io.BufferedReader
import java.io.InputStreamReader
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Floating control panel, written by hand rather than pulled from a plugin: it needs su, logcat and
 * its own state, all of which live here anyway.
 *
 * Behaviour chosen with the module's user: off by default, started explicitly, collapsed to a small
 * bubble, and auto-collapsed a few seconds after a capture so the window is not sitting over the
 * game any longer than the capture needs.
 */
class OverlayService : Service() {

    companion object {
        const val CHANNEL_ID = "overlay"
        const val NOTIF_ID = 4711
        const val ACTION_STOP = "com.rdcparasite.console.STOP_OVERLAY"
        const val AUTO_HIDE_MS = 8000L
        const val POLL_MS = 2500L

        @Volatile
        var running = false
            private set

        /** Set by the Flutter side so the panel can mirror the app's status text. */
        @Volatile
        var statusLine: String = ""
    }

    private lateinit var wm: WindowManager
    private val handler = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()

    private var bubble: View? = null
    private var panel: View? = null

    private var bubbleParams: WindowManager.LayoutParams? = null
    private var panelParams: WindowManager.LayoutParams? = null

    private lateinit var statusView: TextView
    private lateinit var captureView: TextView
    private lateinit var logView: TextView
    private var busy = false
    private var logThread: Thread? = null
    private val logLines = ArrayDeque<String>()

    override fun onBind(intent: Intent?): IBinder? = null



    override fun onCreate() {
        super.onCreate()
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        startForeground(NOTIF_ID, buildNotification())
        addBubble()
        startLogStream()
        handler.postDelayed(poller, POLL_MS)
        running = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        handler.removeCallbacksAndMessages(null)
        removePanel()
        removeBubble()
        logThread?.interrupt()
        pool.shutdownNow()
        super.onDestroy()
    }

    // ------------------------------------------------------------ notification

    private fun buildNotification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(CHANNEL_ID) == null) {
            val ch = NotificationChannel(CHANNEL_ID, "悬浮窗", NotificationManager.IMPORTANCE_LOW)
            ch.description = "RDC Parasite悬浮窗运行中"
            nm.createNotificationChannel(ch)
        }
        val stop = PendingIntent.getService(
            this, 1, Intent(this, OverlayService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val open = PendingIntent.getActivity(
            this, 2, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE
        )
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(this, CHANNEL_ID) else @Suppress("DEPRECATION") Notification.Builder(this)
        return b.setContentTitle("RDC Parasite悬浮窗")
            .setContentText("点通知回到应用，或在这里关闭悬浮窗")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentIntent(open)
            .addAction(
                Notification.Action.Builder(null, "关闭悬浮窗", stop).build()
            )
            .setOngoing(true)
            .build()
    }

    // ------------------------------------------------------------ window plumbing

    /**
     * FLAG_NOT_TOUCH_MODAL matters: without it a non-focusable overlay window on this ROM does not
     * receive touches at all (the panel drew but every tap fell through to the game), and
     * FLAG_LAYOUT_NO_LIMITS is not used because it makes the window's touch region unreliable with a
     * wrap-content height.
     */
    private fun baseParams(w: Int, h: Int, flagsExtra: Int): WindowManager.LayoutParams {
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        val p = WindowManager.LayoutParams(
            w, h, type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or flagsExtra,
            PixelFormat.TRANSLUCENT
        )
        p.gravity = Gravity.TOP or Gravity.START
        p.x = 40
        p.y = 240
        return p
    }

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics
    ).toInt()

    private fun roundRect(color: Int, radiusDp: Int = 14): GradientDrawable =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(radiusDp).toFloat()
            setStroke(dp(1), Color.parseColor("#33FFFFFF"))
        }

    private fun addBubble() {
        val tv = TextView(this).apply {
            text = "RD"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            gravity = Gravity.CENTER
            background = roundRect(Color.parseColor("#CC1F2430"), 20)
        }
        val p = baseParams(dp(46), dp(46), 0)
        // drag to move, tap to expand
        var downX = 0f
        var downY = 0
        var moved = false
        tv.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX
                    downY = p.y
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    if (Math.abs(e.rawX - downX) > dp(6)) moved = true
                    p.x = (e.rawX - dp(23)).toInt()
                    p.y = downY + (e.rawY - e.rawY).toInt() // keep y from the latest move below
                    p.y = (e.rawY - dp(23)).toInt()
                    try {
                        wm.updateViewLayout(tv, p)
                    } catch (_: Exception) {
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) showPanel()
                    true
                }
                else -> false
            }
        }
        bubbleParams = p
        bubble = tv
        try {
            wm.addView(tv, p)
        } catch (e: Exception) {
            OverlayBridge.lastError = "addView failed: $e"
            stopSelf()
        }
    }

    private fun removeBubble() {
        bubble?.let {
            try {
                wm.removeView(it)
            } catch (_: Exception) {
            }
        }
        bubble = null
    }

    private fun button(label: String, onClick: () -> Unit): Button =
        Button(this).apply {
            text = label
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            setTextColor(Color.WHITE)
            background = roundRect(Color.parseColor("#33FFFFFF"), 10)
            minWidth = 0
            minimumWidth = 0
            setPadding(dp(10), dp(4), dp(10), dp(4))
            setOnClickListener { onClick() }
        }

    private fun showPanel() {
        if (panel != null) return
        removeBubble()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundRect(Color.parseColor("#E61A1D24"))
            setPadding(dp(12), dp(10), dp(12), dp(10))
        }
        statusView = TextView(this).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            text = OverlayBridge.stateSummary()
        }
        captureView = TextView(this).apply {
            setTextColor(Color.parseColor("#B9C2D0"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            text = "—"
        }
        logView = TextView(this).apply {
            setTextColor(Color.parseColor("#9FB0C4"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
            maxLines = 6
            text = ""
        }

        val row1 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row1.addView(button("武装") { runCmd("武装", "arm") }, rowParams())
        row1.addView(button("解除") { runCmd("解除", "disarm") }, rowParams())
        row1.addView(button("启动") { runCmd("启动", "launch") }, rowParams())
        row1.addView(button("截帧") { runCmd("截帧", "trigger 1") }, rowParams())

        val row2 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row2.addView(button("收起") { hidePanel() }, rowParams())
        row2.addView(button("隐藏") { stopSelf() }, rowParams())
        row2.addView(button("刷新") { refreshStatus() }, rowParams())

        root.addView(statusView)
        root.addView(captureView)
        root.addView(row1)
        root.addView(row2)
        root.addView(logView)

        val p = baseParams(dp(272), WindowManager.LayoutParams.WRAP_CONTENT, 0)
        p.y = 200
        panelParams = p
        panel = root
        try {
            wm.addView(root, p)
        } catch (_: Exception) {
            panel = null
        }
        // dragging the panel by its status text
        statusView.setOnTouchListener { _, e ->
            if (e.action == MotionEvent.ACTION_MOVE) {
                p.x = (e.rawX - dp(120)).toInt()
                p.y = (e.rawY - dp(14)).toInt()
                try {
                    wm.updateViewLayout(root, p)
                } catch (_: Exception) {
                }
            }
            true
        }
        refreshStatus()
    }

    private fun rowParams(): LinearLayout.LayoutParams =
        LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            .apply { setMargins(dp(3), dp(4), dp(3), dp(4)) }

    private fun hidePanel() {
        removePanel()
        if (bubble == null) addBubble()
    }

    private fun removePanel() {
        panel?.let {
            try {
                wm.removeView(it)
            } catch (_: Exception) {
            }
        }
        panel = null
    }

    // ------------------------------------------------------------ module calls

    private fun runCmd(label: String, args: String) {
        if (busy) return
        busy = true
        captureView.text = "$label …"
        pool.execute {
            val timeout = if (args.startsWith("trigger")) 180000L else 90000L
            val text = AgentClient.exec(this, args, timeout).text
            handler.post {
                busy = false
                captureView.text = if (text.isEmpty()) "$label：无输出" else text.lines().last()
                logLines.addFirst("$label: ${text.lines().last()}")
                refreshStatus()
            }
            // a capture just landed: give the user a moment to read the result, then get out of the way
            if (args.startsWith("trigger")) {
                handler.postDelayed({
                    if (panel != null) hidePanel()
                }, AUTO_HIDE_MS)
            }
        }
    }

    private fun refreshStatus() {
        pool.execute {
            val body = AgentClient.exec(this, "status", 25000).stdout
            OverlayBridge.lastStatusJson = body
            handler.post {
                if (panel != null) {
                    statusView.text = OverlayBridge.stateSummary()
                }
            }
        }
    }

    private val poller = object : Runnable {
        override fun run() {
            if (panel != null) refreshStatus()
            handler.postDelayed(this, POLL_MS)
        }
    }

    private fun startLogStream() {
        logThread = Thread {
            val seen = LinkedHashSet<String>()
            while (!Thread.currentThread().isInterrupted) {
                val r = AgentClient.exec(this, "log 40", 15000)
                r.stdout.split('\n').filter { it.isNotBlank() }.forEach { line ->
                    if (seen.add(line)) handler.post {
                        logLines.addFirst(line)
                        while (logLines.size > 40) logLines.removeLast()
                        if (panel != null) logView.text = logLines.take(6).joinToString("\n")
                    }
                }
                while (seen.size > 2000) seen.remove(seen.first())
                try {
                    Thread.sleep(2500)
                } catch (e: InterruptedException) {
                    break
                }
            }
        }
        logThread?.start()
    }

}
