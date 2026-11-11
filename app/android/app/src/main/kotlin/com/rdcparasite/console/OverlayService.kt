package com.rdcparasite.console

import android.app.AlertDialog
import org.json.JSONObject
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
import android.graphics.drawable.RippleDrawable
import android.graphics.drawable.StateListDrawable
import android.content.res.ColorStateList
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.TypedValue
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Floating control panel, written by hand rather than pulled from a plugin: it needs su, logcat and
 * its own state, all of which live here anyway.
 *
 * Behaviour chosen with the module's user: off by default, started explicitly, collapsed to a small
 * bubble, and auto-collapsed a few seconds after a capture so the window is not sitting over the
 * game any longer than the capture needs.
 */
class OverlayService : Service() {
    private class TouchPanel(context: Context, val onTouchStarted: () -> Unit) : LinearLayout(context) {
        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            if (event.actionMasked == MotionEvent.ACTION_DOWN) onTouchStarted()
            val handled = super.dispatchTouchEvent(event)
            if (event.actionMasked == MotionEvent.ACTION_DOWN || event.actionMasked == MotionEvent.ACTION_UP)
                Log.i("ParasiteOverlay", "touch action=${event.actionMasked} raw=${event.rawX},${event.rawY} handled=$handled")
            return handled
        }
    }

    companion object {
        const val CHANNEL_ID = "overlay"
        const val NOTIF_ID = 4711
        const val ACTION_STOP = "com.rdcparasite.console.STOP_OVERLAY"
        const val AUTO_HIDE_MS = 8000L
        const val POLL_MS = 2500L
        const val DISARM_WARNING_MS = 3000L

        // ------------------------------------------------------------ design tokens
        //
        // Mirrors the Flutter tokens in app/lib/theme.dart so the overlay and the app read as one
        // surface. The overlay always floats on top of the game, so it stays on the dark palette
        // regardless of the app's own light/dark theme.

        // Dark card surface: theme.dart 0xFF1B1E24, at 90% so the game shows through faintly.
        val SURFACE_CARD = Color.parseColor("#E61B1E24")

        // Dark page surface: theme.dart 0xFF111318, near-opaque so panel text stays readable.
        val SURFACE_PANEL = Color.parseColor("#F0111318")

        // Resting fill of a control button.
        val CONTROL_BG = Color.parseColor("#26FFFFFF")

        // Pressed fill and ripple, tinted with the dark seed (0xFF7D95FF) and the primary it
        // generates (~#B6C4FF).
        val CONTROL_BG_PRESSED = Color.parseColor("#4D7D95FF")
        val CONTROL_RIPPLE = Color.parseColor("#66B6C4FF")

        // 1dp hairline shared by every rounded surface, including the buttons.
        val HAIRLINE = Color.parseColor("#33FFFFFF")

        // Panel body text is pure white; these are the two dimmer tiers below it.
        val TEXT_SECONDARY = Color.parseColor("#B9C2D0")
        val TEXT_TERTIARY = Color.parseColor("#9FB0C4")

        // Corner radii in dp, matching the Radii tokens in theme.dart.
        const val RADIUS_BUBBLE = 20
        const val RADIUS_PANEL = 16
        const val RADIUS_CONTROL = 12
        const val RADIUS_NOTICE = 24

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
    @Volatile private var destroyed = false
    @Volatile private var generation = 0
    private fun submit(action: () -> Unit) {
        if (destroyed) return
        val expected = generation
        try { pool.execute { if (!destroyed && generation == expected) action() } }
        catch (e: java.util.concurrent.RejectedExecutionException) { Log.w("ParasiteOverlay", "Service stopped", e) }
    }
    private fun post(action: () -> Unit) {
        val expected = generation
        handler.post { if (!destroyed && generation == expected) action() }
    }

    private var bubble: View? = null
    private var panel: View? = null
    private var disarmNotice: View? = null

    private var bubbleParams: WindowManager.LayoutParams? = null
    private var panelParams: WindowManager.LayoutParams? = null

    private lateinit var statusView: TextView
    private lateinit var captureView: TextView
    private var commandMessage = "—"
    private val collapseAfterCapture = Runnable { if (!destroyed && panel != null && !busy) hidePanel() }
    private lateinit var logView: TextView
    private var busy = false
    private var captureRequestPending = false
    private var leaseOwner = ""
    private var liveStatus = JSONObject()
    private var controlVersion = 0L
    private var fullStatusAt = 0L
    private var candidates = listOf<JSONObject>()
    private var attemptedCandidate = ""
    private var reconnectAttempt = 0
    private var reconnectAt = 0L
    private var fullPending = false
    private var selectedCandidate: JSONObject? = null
    private var autoConnect = true
    private var dialog: AlertDialog? = null
    private var captureButton: Button? = null
    private var cycleButton: Button? = null

    private val statusPending = AtomicBoolean(false)
    private val resultListener: (String, String) -> Unit = { id, message ->
        // The confirmation prefix is localized, so compare against the same table the producer used.
        if (message.startsWith(NativeStrings.t(this, Msg.realtimeResultConfirmedPrefix))) post { setCommandMessage("$message · $id"); refreshStatus() }
    }
    /**
     * Rebuilds the foreground notification and the open panel in the new language. Registered in
     * onCreate and removed in onDestroy; the callback runs on the saving thread, so hop to main.
     */
    private val localeListener: () -> Unit = {
        handler.post {
            if (destroyed) return@post
            startForeground(NOTIF_ID, buildNotification())
            dialog?.dismiss(); dialog = null
            if (panel != null) {
                val x = panelParams?.x ?: 0
                val y = panelParams?.y ?: 0
                removePanel()
                showPanel()
                panelParams?.let { params ->
                    params.x = x; params.y = y
                    panel?.let { wm.updateViewLayout(it, params) }
                }
            }
        }
    }
    private val logLines = ArrayDeque<String>()

    override fun onBind(intent: Intent?): IBinder? = null



    override fun onCreate() {
        super.onCreate()
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        CaptureNotifications.initialize(this)
        startForeground(NOTIF_ID, buildNotification())
        if (!addBubble()) return
        OverlayBridge.liveTargetJson = ""
        leaseOwner = TargetLease.start(this)
        RealtimeClient.progressListeners.add(resultListener)
        refreshStatus()
        startLogStream()
        handler.postDelayed(poller, POLL_MS)
        running = true
        AppLocale.listeners.add(localeListener)
        OverlayBridge.publishRunning(true)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onDestroy() {
        RealtimeClient.progressListeners.remove(resultListener)
        TargetLease.stop(this, leaseOwner)
        dialog?.dismiss(); dialog = null
        AppLocale.listeners.remove(localeListener)
        destroyed = true; generation++
        OverlayBridge.liveTargetJson = ""
        running = false
        handler.removeCallbacksAndMessages(null)
        removeDisarmNotice()
        removePanel()
        removeBubble()
        OverlayBridge.publishRunning(false)
        RuntimeLogs.unsubscribe(this)
        pool.shutdownNow()
        super.onDestroy()
    }

    // ------------------------------------------------------------ notification

    private fun buildNotification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, NativeStrings.t(this, Msg.overlayChannelName), NotificationManager.IMPORTANCE_LOW).apply {
                description = NativeStrings.t(this@OverlayService, Msg.overlayChannelDescription)
            }
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, OverlayService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val open = PendingIntent.getActivity(
            this, 2, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE
        )
        val b = Notification.Builder(this, CHANNEL_ID)
        return b.setContentTitle(NativeStrings.t(this, Msg.overlayNotificationTitle))
            .setContentText(NativeStrings.t(this, Msg.overlayNotificationText))
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentIntent(open)
            .addAction(
                Notification.Action.Builder(null, NativeStrings.t(this, Msg.overlayStopAction), stop).build()
            )
            .setOngoing(true)
            .build()
    }

    // ------------------------------------------------------------ window plumbing

    /**
     * A non-focusable application overlay lets outside touches reach the game. Actual window and
     * button bounds are logged; absent agent requests alone do not diagnose input dispatch.
     */
    private fun baseParams(w: Int, h: Int, flagsExtra: Int): WindowManager.LayoutParams {
        val p = WindowManager.LayoutParams(
            w, h, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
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

    private fun roundRect(color: Int, radiusDp: Int = RADIUS_PANEL): GradientDrawable =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(radiusDp).toFloat()
            setStroke(dp(1), HAIRLINE)
        }

    private fun addBubble(): Boolean {
        val tv = TextView(this).apply {
            text = "RD"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            gravity = Gravity.CENTER
            background = roundRect(SURFACE_CARD, RADIUS_BUBBLE)
        }
        val p = baseParams(dp(46), dp(46), 0)
        // drag to move, tap to expand
        var downX = 0f
        var downRawY = 0f
        var downY = 0
        var startX = 0
        var moved = false
        tv.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX
                    downRawY = e.rawY
                    downY = p.y
                    startX = p.x
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    if (Math.abs(e.rawX - downX) > dp(6) || Math.abs(e.rawY - downRawY) > dp(6)) moved = true
                    p.x = startX + (e.rawX - downX).toInt()
                    p.y = downY + (e.rawY - downRawY).toInt()
                    clampPosition(tv, p)
                    wm.updateViewLayout(tv, p)
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) post { showPanel() }
                    true
                }
                else -> false
            }
        }
        bubbleParams = p
        try {
            wm.addView(tv, p)
            // Only track the view once it is actually attached; on failure the
            // catch stops the service and removeBubble must not see a dead view.
            bubble = tv
            return true
        } catch (e: Exception) {
            OverlayBridge.lastError = "addView failed: $e"
            stopSelf()
            return false
        }
    }

    private fun removeBubble() {
        bubble?.let { wm.removeView(it) }
        bubble = null
    }

    private fun clampPosition(view: View, p: WindowManager.LayoutParams) {
        val metrics = resources.displayMetrics
        p.x = p.x.coerceIn(0, (metrics.widthPixels - view.width).coerceAtLeast(0))
        p.y = p.y.coerceIn(0, (metrics.heightPixels - view.height - dp(32)).coerceAtLeast(0))
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        post {
            for ((view, params) in listOf(bubble to bubbleParams, panel to panelParams)) {
                if (view != null && params != null) {
                    clampPosition(view, params)
                    wm.updateViewLayout(view, params)
                    if (view == panel && view is LinearLayout) view.post { logPanelBounds(view, params) }
                }
            }
        }
    }

    private fun pressBackground(): RippleDrawable {
        val states = StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), roundRect(CONTROL_BG_PRESSED, RADIUS_CONTROL))
            addState(intArrayOf(), roundRect(CONTROL_BG, RADIUS_CONTROL))
        }
        // The mask has to stay opaque white: it is the clip shape, not a palette colour.
        return RippleDrawable(ColorStateList.valueOf(CONTROL_RIPPLE), states, roundRect(Color.WHITE, RADIUS_CONTROL))
    }
    /** [op] is the stable operation id for logs; [label] is the localized display text. */
    private fun button(label: String, op: String, onClick: () -> Unit): Button =
        Button(this).apply {
            text = label
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            // Longer translations (ja "キャプチャ", zh "下一个窗口") have to shrink instead of
            // wrapping: a wrapped label makes its row taller and clips the row below it at this
            // panel width. Auto-size keeps every language on one line (minSdk is 26).
            isSingleLine = true
            setAutoSizeTextTypeUniformWithConfiguration(7, 12, 1, TypedValue.COMPLEX_UNIT_SP)
            setTextColor(Color.WHITE)
            background = pressBackground()
            minWidth = 0
            minimumWidth = 0
            setPadding(dp(10), dp(4), dp(10), dp(4))
            setOnClickListener { handler.removeCallbacks(collapseAfterCapture); Log.i("ParasiteOverlay", "click=$op"); Log.i("ParasiteTiming", "click=$op elapsed_ms=${SystemClock.elapsedRealtime()}"); onClick() }
        }

    private fun showPanel() {
        handler.removeCallbacks(collapseAfterCapture)
        if (destroyed || panel != null) return
        removeBubble()

        val root = TouchPanel(this) { handler.removeCallbacks(collapseAfterCapture) }.apply {
            orientation = LinearLayout.VERTICAL
            background = roundRect(SURFACE_PANEL)
            setPadding(dp(12), dp(10), dp(12), dp(10))
        }
        statusView = TextView(this).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            text = OverlayBridge.stateSummary(this@OverlayService)
        }
        captureView = TextView(this).apply {
            setTextColor(TEXT_SECONDARY)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            text = commandMessage
        }
        logView = TextView(this).apply {
            setTextColor(TEXT_TERTIARY)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
            maxLines = 6
            minLines = 6
            text = ""
        }

        val armLabel = NativeStrings.t(this, Msg.overlayButtonArm)
        val disarmLabel = NativeStrings.t(this, Msg.overlayButtonDisarm)
        val launchLabel = NativeStrings.t(this, Msg.overlayButtonLaunch)
        val captureLabel = NativeStrings.t(this, Msg.overlayButtonCapture)
        val row1 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row1.addView(button(armLabel, "arm") { runCmd(armLabel, "control arm") }, rowParams())
        row1.addView(button(disarmLabel, "disarm") { runCmd(disarmLabel, "control disarm") }, rowParams())
        row1.addView(button(launchLabel, "launch") { runCmd(launchLabel, "launch") }, rowParams())
        captureButton = button(captureLabel, "trigger") {
            val session = liveStatus.optString("session")
            val rejection = captureRejection()
            if (rejection == null) runCmd(captureLabel, "target trigger $session 1")
            else setCommandMessage(rejection)
        }
        row1.addView(captureButton, rowParams())
        val rowConnection = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        rowConnection.addView(button(NativeStrings.t(this, Msg.overlayButtonConnect), "connect") { chooseConnection() }, rowParams())
        val disconnectLabel = NativeStrings.t(this, Msg.overlayButtonDisconnect)
        rowConnection.addView(button(disconnectLabel, "disconnect") {
            autoConnect = false
            val session = liveStatus.optString("session")
            if (session.isNotEmpty()) runCmd(disconnectLabel, "target release $session")
            else setCommandMessage(NativeStrings.t(this, Msg.overlayNoConnection))
        }, rowParams())
        val cycleLabel = NativeStrings.t(this, Msg.overlayButtonNextWindow)
        cycleButton = button(cycleLabel, "cycle") { runCmd(NativeStrings.t(this, Msg.overlayLabelCycle), "target cycle ${liveStatus.optString("session")}") }
        cycleButton?.apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f)
            setPadding(dp(4), dp(4), dp(4), dp(4)); maxLines = 1
        }
        rowConnection.addView(cycleButton, rowParams())

        val row2 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row2.addView(button(NativeStrings.t(this, Msg.overlayButtonCollapse), "collapse") { hidePanel() }, rowParams())
        row2.addView(button(NativeStrings.t(this, Msg.overlayButtonHide), "hide") { stopSelf() }, rowParams())
        row2.addView(button(NativeStrings.t(this, Msg.overlayButtonRefresh), "refresh") { setCommandMessage(NativeStrings.t(this, Msg.overlayRefreshing)); refreshStatus() }, rowParams())

        root.addView(statusView)
        root.addView(captureView)
        root.addView(row1)
        root.addView(rowConnection)
        root.addView(row2)
        updateControlButtons()
        root.addView(logView)

        val p = baseParams(dp(272), WindowManager.LayoutParams.WRAP_CONTENT, 0)
        p.y = 200
        panelParams = p
        panel = root
        if (!attachPanelSafely({ wm.addView(root, p) }, { e ->
            panel = null; panelParams = null
            OverlayBridge.lastError = NativeStrings.t(this, Msg.overlayPanelCreateFailed, e.message)
            Log.e("ParasiteOverlay", OverlayBridge.lastError, e)
        }, { addBubble() }, { stopSelf() })) return
        // Drag only the header, preserving the finger-to-window offset.
        var dragX = 0f; var dragY = 0f; var startX = 0; var startY = 0
        statusView.setOnTouchListener { _, e ->
            if (e.action == MotionEvent.ACTION_DOWN) {
                dragX = e.rawX; dragY = e.rawY; startX = p.x; startY = p.y
            } else if (e.action == MotionEvent.ACTION_MOVE) {
                p.x = startX + (e.rawX - dragX).toInt()
                p.y = startY + (e.rawY - dragY).toInt()
                clampPosition(root, p)
                wm.updateViewLayout(root, p)
            } else if (e.action == MotionEvent.ACTION_UP) root.post { logPanelBounds(root, p) }
            true
        }
        refreshStatus()
        root.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            root.post { logPanelBounds(root, p) }
        }
        root.post { logPanelBounds(root, p) }
    }

    private fun logPanelBounds(root: LinearLayout, p: WindowManager.LayoutParams) {
        val rect = android.graphics.Rect()
        val location = IntArray(2)
        root.getLocationOnScreen(location)
        rect.set(location[0], location[1], location[0] + root.width, location[1] + root.height)
        Log.i("ParasiteOverlay", "panel bounds=$rect flags=${p.flags}")
        for (r in 0 until root.childCount) {
            val row = root.getChildAt(r) as? LinearLayout ?: continue
            for (i in 0 until row.childCount) {
                val child = row.getChildAt(i) as? Button ?: continue
                child.getLocationOnScreen(location)
                rect.set(location[0], location[1], location[0] + child.width, location[1] + child.height)
                Log.i("ParasiteOverlay", "button=${child.text} bounds=$rect enabled=${child.isEnabled}")
            }
        }
    }

    private fun rowParams(): LinearLayout.LayoutParams =
        LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            .apply { setMargins(dp(3), dp(4), dp(3), dp(4)) }

    private fun hidePanel() {
        removePanel()
        if (bubble == null) addBubble()
    }

    private fun removePanel() {
        panel?.let { wm.removeView(it) }
        panel = null
    }

    // ------------------------------------------------------------ module calls

    private fun runCmd(label: String, args: String) {
        if (destroyed) return
        if (busy) { setCommandMessage(NativeStrings.t(this, if (liveStatus.optBoolean("capturing")) Msg.overlayCapturingRetry else Msg.overlayBusyRetry)); return }
        busy = true
        captureRequestPending = args.startsWith("target trigger") || args.startsWith("trigger")
        controlVersion++
        updateControlButtons()
        if (args == "control disarm") {
            warnBeforeDisarm(label, args)
            return
        }
        executeCmd(label, args)
    }

    private fun warnBeforeDisarm(label: String, args: String) {
        val notice = TextView(this).apply {
            text = NativeStrings.t(this@OverlayService, Msg.overlayDisarmNotice)
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            gravity = Gravity.CENTER
            setPadding(dp(24), dp(14), dp(24), dp(14))
            maxWidth = minOf(dp(360), resources.displayMetrics.widthPixels - dp(32))
            background = roundRect(SURFACE_CARD, RADIUS_NOTICE)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_ASSERTIVE
        }
        val params = baseParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            x = 0
            y = resources.displayMetrics.heightPixels / 5
            // Keep a non-touchable overlay within Android's obscuring-opacity limit.
            alpha = 0.8f
        }
        try {
            wm.addView(notice, params)
            disarmNotice = notice
            setCommandMessage(NativeStrings.t(this, Msg.overlayDisarmStarting))
            // Start the delay once the notice is attached and laid out, not on the worker thread.
            notice.post {
                if (destroyed || disarmNotice !== notice) return@post
                Log.i("ParasiteOverlay", "disarm warning shown; delay=${DISARM_WARNING_MS}ms")
                val deadline = SystemClock.uptimeMillis() + DISARM_WARNING_MS
                val countdown = object : Runnable {
                    override fun run() {
                        if (destroyed || disarmNotice !== notice) return
                        val remaining = (deadline - SystemClock.uptimeMillis()).coerceAtLeast(0)
                        val seconds = (remaining + 999) / 1000
                        Log.i("ParasiteOverlay", "disarm countdown=$seconds")
                        if (seconds == 0L) {
                            removeDisarmNotice()
                            executeCmd(label, args)
                        } else {
                            setCommandMessage(NativeStrings.t(this@OverlayService, Msg.overlayDisarmCountdown, seconds))
                            handler.postAtTime(this, deadline - (seconds - 1) * 1000)
                        }
                    }
                }
                countdown.run()
            }
        } catch (e: Exception) {
            removeDisarmNotice()
            busy = false
            setCommandMessage(NativeStrings.t(this, Msg.overlayDisarmNoticeFailed))
            Log.w("ParasiteOverlay", "Cannot show disarm warning", e)
        }
    }

    private fun removeDisarmNotice() {
        disarmNotice?.let { wm.removeView(it) }
        disarmNotice = null
    }

    private fun executeCmd(label: String, args: String) {
        if (destroyed) return
        setCommandMessage(if (args == "control disarm") NativeStrings.t(this, Msg.overlayDisarmNow) else NativeStrings.t(this, Msg.overlayCommandRunning, label))
        Log.i("ParasiteOverlay", "execute=$args")
        val requestStarted = SystemClock.elapsedRealtime()
        val isTarget = args.startsWith("target")
        val capture = isCaptureCommand(args.trim().split(Regex("\\s+")))
        // AgentClient re-derives the capture budget itself; non-capture commands use the plain cap.
        submit {
            val reply = AgentClient.exec(this, args, 90000L, requestStarted) { post { setCommandMessage(NativeStrings.t(this, Msg.overlayCommandSent, liveStatus.optInt("pid"))) } }
            val text = reply.text
            post {
                busy = false; captureRequestPending = false
                controlVersion++
                if (args == "control arm" || args == "control disarm") {
                    OverlayBridge.publishControl(args.substringAfter(' '), reply)
                }
                val result = runCatching { JSONObject(text) }.getOrNull()
                if (args.startsWith("target trigger") && reply.ok && result?.optInt("code", 1) == 0) {
                    liveStatus.put("capturing", false)
                    liveStatus.put("version", maxOf(liveStatus.optLong("version", 0), result.optLong("status_version", 0)))
                    Log.i("ParasiteTiming", "capture request=${result.optString("request_id")} started=$requestStarted sent=${result.optDouble("sent_elapsed_ms")} completed=${result.optDouble("completed_elapsed_ms")} ready=${SystemClock.elapsedRealtime()}")
                }
                if (args.startsWith("target connect") && result?.has("state") == true) applyLiveControl(result)
                else if (isTarget && !reply.ok)
                    OverlayBridge.statusReadError = text
                else if (args.startsWith("target release"))
                    applyLiveControl(JSONObject().put("state", "disconnected").put("windows", JSONObject.NULL))
                val commandOutput = result?.optString("output")?.takeIf { it.isNotEmpty() }
                setCommandMessage(result?.optString("message")?.takeIf { it.isNotEmpty() } ?: commandOutput?.lines()?.last() ?: if (text.isEmpty()) NativeStrings.t(this, Msg.overlayCommandNoOutput, label) else text.lines().last())
                updateControlButtons()
                Log.i("ParasiteTiming", "ui_ready elapsed_ms=${SystemClock.elapsedRealtime()} request_started=$requestStarted")
                logLines.addFirst("$label: ${text.lines().last()}")
                refreshStatus()
            }
            // a capture just landed: give the user a moment to read the result, then get out of the way
            if (capture) {
                handler.removeCallbacks(collapseAfterCapture)
                handler.postDelayed(collapseAfterCapture, AUTO_HIDE_MS)
            }
        }
    }

    private fun setCommandMessage(message: String) {
        Log.i("ParasiteOverlay", "result=$message")
        commandMessage = message
        if (::captureView.isInitialized) captureView.text = message
    }

    /** null when a capture may start, else the human-readable rejection reason. */
    private fun captureRejection(): String? {
        if (busy || liveStatus.optBoolean("capturing")) return NativeStrings.t(this, Msg.overlayCaptureBusy)
        if (liveStatus.optBoolean("target_frozen")) return NativeStrings.t(this, Msg.overlayTargetFrozen)
        if ((AgentClient.realtimeControl || AgentClient.statusProbeRequired) && RealtimeClient.marker(this) == null)
            return NativeStrings.t(this, Msg.overlayRealtimeNotReady)
        if (liveStatus.optString("state") != "connected" || liveStatus.optInt("windows", 0) == 0 ||
            liveStatus.optJSONArray("apis").objects().none { it.optBoolean("presenting") && it.optBoolean("supported") })
            return NativeStrings.t(this, Msg.overlayConnectFirst)
        return null
    }

    private fun updateControlButtons() {
        // Keep touch feedback and an explicit rejection available even while the operation is busy.
        captureButton?.alpha = if (captureRejection() == null) 1f else 0.4f
        val canCycle = !busy && !liveStatus.optBoolean("target_frozen") &&
            (!AgentClient.statusProbeRequired || RealtimeClient.marker(this) != null) &&
            liveStatus.optString("state") == "connected" &&
            !liveStatus.optBoolean("capturing") && liveStatus.optInt("windows", 0) > 1
        cycleButton?.alpha = if (canCycle) 1f else 0.4f
    }

    private fun chooseConnection() {
        if (destroyed) return
        if (captureRequestPending || liveStatus.optBoolean("capturing")) { setCommandMessage(NativeStrings.t(this, Msg.overlaySelectingCapturing)); return }
        if (busy) { setCommandMessage(NativeStrings.t(this, Msg.overlaySelectingBusy)); return }
        if (liveStatus.optString("state") == "busy" && selectedCandidate != null) {
            val candidate = selectedCandidate!!
            showDialog(AlertDialog.Builder(this).setTitle(NativeStrings.t(this, Msg.overlayTakeoverTitle))
                .setMessage(NativeStrings.t(this, Msg.overlayTakeoverMessage,
                    liveStatus.optString("client", NativeStrings.t(this, Msg.commonOtherClient))))
                .setNeutralButton(NativeStrings.t(this, Msg.overlayButtonOtherProcess)) { _, _ -> showConnectionChoices() }
                .setNegativeButton(NativeStrings.t(this, Msg.overlayButtonCancel), null)
                .setPositiveButton(NativeStrings.t(this, Msg.overlayButtonTakeover)) { _, _ -> connectCandidate(candidate, true) }.create())
            return
        }
        busy = true; updateControlButtons()
        submit {
            val result = AgentClient.exec(this, "target list", 15000)
            post {
                busy = false
                if (!result.ok) { setCommandMessage(result.text); updateControlButtons(); return@post }
                val items = runCatching { JSONObject(result.stdout).optJSONArray("candidates") }.getOrNull()
                candidates = items.objects()
                showConnectionChoices()
            }
        }
    }

    private fun showConnectionChoices() {
        if (candidates.isEmpty()) { setCommandMessage(NativeStrings.t(this, Msg.overlayWaitForProcess)); attemptedCandidate = ""; refreshStatus(); return }
        if (candidates.size == 1) { connectCandidate(candidates.first()); return }
        val labels = candidates.map { "${it.optString("process")} · PID ${it.optInt("pid")} · ${it.optInt("port")}" }.toTypedArray()
        val adapter = object : android.widget.ArrayAdapter<String>(this, android.R.layout.simple_list_item_1, labels) {
            override fun getView(position: Int, convertView: View?, parent: android.view.ViewGroup): View =
                super.getView(position, convertView, parent).apply { background = pressBackground() }
        }
        showDialog(AlertDialog.Builder(this).setTitle(NativeStrings.t(this, Msg.overlayChooseProcessTitle, candidates.size))
            .setAdapter(adapter) { _, which -> connectCandidate(candidates[which]) }.setNegativeButton(NativeStrings.t(this, Msg.overlayButtonCancel), null).create())
    }

    private fun showDialog(value: AlertDialog) {
        dialog?.dismiss(); dialog = value
        value.window?.setType(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY)
        try { value.show() } catch (e: Exception) { setCommandMessage(NativeStrings.t(this, Msg.overlayDialogFailed, e.message)); dialog = null }
    }

    private fun connectCandidate(candidate: JSONObject, force: Boolean = false) {
        if (destroyed) return
        if (captureRequestPending || liveStatus.optBoolean("capturing")) { setCommandMessage(NativeStrings.t(this, Msg.overlaySelectingCapturing)); return }
        if (busy) { setCommandMessage(NativeStrings.t(this, Msg.overlayPreviousBusy)); return }
        // The idempotent guard must run before any state mutation below (backoff, messages).
        if (liveStatus.optString("state") == "connected" && liveStatus.optInt("pid") == candidate.optInt("pid") && liveStatus.optString("start_time") == candidate.optString("start_time")) { setCommandMessage(NativeStrings.t(this, Msg.overlayAlreadyConnected)); return }
        selectedCandidate = candidate
        if (candidate.optBoolean("frozen")) { setCommandMessage(NativeStrings.t(this, Msg.overlayCandidateFrozen, candidate.optInt("pid"))); return }
        attemptedCandidate = "${candidate.optInt("pid")}:${candidate.optString("start_time")}:${candidate.optInt("port")}"
        autoConnect = true
        reconnectAt = SystemClock.elapsedRealtime() + longArrayOf(1000, 2000, 5000, 10000)[minOf(reconnectAttempt++, 3)]
        val command = "target connect ${candidate.optInt("pid")} ${candidate.optString("start_time")} ${candidate.optInt("port")} $leaseOwner ${if (force) 1 else 0}"
        setCommandMessage(NativeStrings.t(this, Msg.overlayConnecting, candidate.optInt("pid")))
        if (liveStatus.optString("state") == "connected") {
            busy = true; controlVersion++; updateControlButtons()
            val session = liveStatus.optString("session")
            submit {
                val released = AgentClient.exec(this, "target release $session", 15000)
                post { busy = false; controlVersion++; if (released.ok) runCmd(NativeStrings.t(this, Msg.overlayLabelConnect), command) else { setCommandMessage(released.text); refreshStatus() } }
            }
        } else runCmd(NativeStrings.t(this, Msg.overlayLabelConnect), command)
    }

    private fun applyLiveControl(control: JSONObject) {
        if (control.optString("instance") == liveStatus.optString("instance") && control.optLong("version", 0) < liveStatus.optLong("version", 0)) return
        if (liveStatus.optBoolean("target_frozen") && !control.optBoolean("target_frozen")) { reconnectAttempt = 0; reconnectAt = 0 }
        liveStatus = control
        if (control.optString("state") == "connected") { reconnectAttempt = 0; reconnectAt = 0 }
        OverlayBridge.statusReadError = ""
        OverlayBridge.liveTargetJson = control.toString()
        OverlayBridge.liveUpdatedAt = control.optLong("updated_at", 0).takeIf { it > 0 }?.times(1000) ?: System.currentTimeMillis()
        if (panel != null) statusView.text = OverlayBridge.stateSummary(this)
    }

    private fun refreshStatus() {
        if (destroyed || !statusPending.compareAndSet(false, true)) return
        TargetLease.renew(this)
        val expectedControlVersion = controlVersion
        submit {
            try {
                val controlResult = AgentClient.exec(this, "target status", 3000)
                val control = if (controlResult.ok) runCatching { JSONObject(controlResult.stdout) }.getOrNull() else null
                val list = if (control != null && control.optString("state") !in listOf("connected", "connecting", "busy") && !busy)
                    AgentClient.exec(this, "target list", 3000).stdout else ""
                post {
                    if (expectedControlVersion != controlVersion) return@post
                    if (control != null) applyLiveControl(control)
                    else OverlayBridge.statusReadError = controlResult.text
                    if (list.isNotEmpty()) {
                        val items = runCatching { JSONObject(list).optJSONArray("candidates") }.getOrNull()
                        candidates = items.objects()
                    }
                    if (panel != null) statusView.text = OverlayBridge.stateSummary(this)
                    updateControlButtons()
                    if (!busy && autoConnect && control != null && control.optString("state") !in listOf("connected", "connecting", "busy") && SystemClock.elapsedRealtime() >= reconnectAt) {
                        val preferred = selectedCandidate?.let { selected -> candidates.firstOrNull { it.optInt("pid") == selected.optInt("pid") && it.optString("start_time") == selected.optString("start_time") && it.optInt("port") == selected.optInt("port") } }
                        val candidate = if (selectedCandidate == null) candidates.singleOrNull() else preferred
                        if (candidate != null && !candidate.optBoolean("frozen")) connectCandidate(candidate)
                    }
                }
            } finally { statusPending.set(false) }
        }
        if (!fullPending && SystemClock.elapsedRealtime() - fullStatusAt > 15000) {
            fullPending = true
            val expected = controlVersion
            submit {
                val result = AgentClient.exec(this, "status", 25000)
                post {
                    fullPending = false
                    if (result.ok && expected == controlVersion) { OverlayBridge.lastStatusJson = result.stdout; fullStatusAt = SystemClock.elapsedRealtime() }
                    if (panel != null) statusView.text = OverlayBridge.stateSummary(this)
                }
            }
        }
    }

    private val poller = object : Runnable {
        override fun run() {
            if (destroyed) return
            refreshStatus()
            handler.postDelayed(this, if (busy) 100L else 1000L)
        }
    }

    private fun startLogStream() {
        RuntimeLogs.subscribe(this, this) { line -> post {
            logLines.addFirst(line)
            while (logLines.size > 40) logLines.removeLast()
            if (panel != null) logView.text = logLines.take(6).joinToString("\n")
        }
        }
    }

}
