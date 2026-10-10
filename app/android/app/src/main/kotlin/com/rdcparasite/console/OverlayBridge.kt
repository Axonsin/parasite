package com.rdcparasite.console

import android.content.Context
import android.content.Intent
import android.os.Build
import android.graphics.Color
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import org.json.JSONObject

/**
 * Shared state between the Flutter side and the overlay service. Both live in the same process, so
 * a singleton is enough - the overlay uses the shared root agent and this carries the last status
 * snapshot and the summary line.
 */
object OverlayBridge {
    // Service lifecycle and Flutter channel callbacks both run on Android main thread.
    val runningListeners = mutableSetOf<(Boolean) -> Unit>()
    fun publishRunning(running: Boolean) {
        runningListeners.toList().forEach { listener -> runCatching { listener(running) } }
    }


    @Volatile
    var lastStatusJson: String = ""
    @Volatile var statusReadError: String = ""
    @Volatile var liveUpdatedAt: Long = 0

    // The running overlay owns its connection snapshot; Flutter status may have started earlier.
    @Volatile var liveTargetJson: String = ""

    /** Why the last start failed (e.g. a SecurityException from addView), shown by the app. */
    @Volatile
    var lastError: String = ""

    /** Compact one-liner for the overlay header, derived from the last `rdoc.sh status` snapshot. */
    private fun statusWithDot(text: String, color: Int): CharSequence =
        SpannableString("● $text").apply {
            setSpan(ForegroundColorSpan(color), 0, 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }

    fun stateSummary(): CharSequence {
        return try {
            val j = JSONObject(lastStatusJson.ifBlank { "{}" })
            val armed = j.optBoolean("armed", false)
            val targets = j.optJSONArray("targets")
            val active = j.optJSONObject("config")?.optString("active_target") ?: ""
            val target = (0 until (targets?.length() ?: 0)).map { targets!!.getJSONObject(it) }
                .firstOrNull { it.optString("package") == active } ?: targets?.optJSONObject(0)
            val pkg = target?.optString("package") ?: runCatching { JSONObject(liveTargetJson).optString("package") }.getOrDefault("").ifBlank { "目标状态未知" }
            val captures = j.optJSONArray("captures")
            val caps = (0 until (captures?.length() ?: 0)).count {
                val owner = captures!!.getJSONObject(it).optString("package")
                owner.isEmpty() || owner == pkg
            }
            val control = if (liveTargetJson.isNotEmpty()) JSONObject(liveTargetJson) else j.optJSONObject("target_control")
            val connected = control?.optString("state") == "connected" && !control.optBoolean("target_frozen")
            val connection = if (control?.optBoolean("target_frozen") == true) "PID ${control.optInt("pid")} 被系统冻结，请恢复前台" else when (control?.optString("state")) {
                "connected" -> "已连接 PID ${control.optInt("pid")}"
                "connecting" -> "连接中"
                "busy" -> "上次连接被 ${control.optString("client", "其他客户端")} 占用"
                "error" -> "连接状态读取失败"
                else -> if (j.optJSONObject("capabilities")?.optBoolean("live_target_control") != true) "连接控制需升级 v0.8.0 模块" else control?.optString("message").orEmpty().ifBlank { "未连接" }
            }
            val apis = control?.optJSONArray("apis")
            val apiText = (0 until (apis?.length() ?: 0)).joinToString(" · ") {
                val api = apis!!.getJSONObject(it)
                val state = if (!api.optBoolean("supported")) "不支持捕获" else if (api.optBoolean("presenting")) "Presenting" else "未 Present"
                "${api.optString("name")} ($state)" + api.optString("supportMessage").let { msg -> if (msg.isEmpty()) "" else ": $msg" }
            }.ifEmpty { "等待 API 上报" }
            val count = if (control == null || control.isNull("windows")) "等待上报" else control.optInt("windows").toString()
            val selection = j.optJSONObject("layer_selection")
            val deployments = selection?.optJSONArray("deployments")
            val actual = (0 until (deployments?.length() ?: 0)).map { deployments!!.getJSONObject(it) }.firstOrNull { it.optString("target") == pkg }
            val source = actual?.optString("source") ?: selection?.optString("source", "来源未知") ?: "来源未知"
            val armedText = if (!j.has("armed")) "武装状态未知" else if (armed) "已武装" else "未武装"
            val stamp = if (liveUpdatedAt == 0L) "未知" else java.text.SimpleDateFormat("HH:mm:ss", java.util.Locale.getDefault()).format(java.util.Date(liveUpdatedAt))
            val freshText = "\n更新 $stamp" + if (statusReadError.isEmpty()) "" else " · 通信读取失败，保留最近状态：$statusReadError"
            val summary = "捕获层 $source\n$armedText  $pkg\n$connection · 可捕获窗口 $count\n$apiText\n产物 $caps$freshText"
            statusWithDot(summary, Color.parseColor(if (connected && statusReadError.isEmpty()) "#69DB8C" else "#FFCA70"))
        } catch (e: Exception) {
            statusWithDot("状态解析失败", Color.LTGRAY)
        }
    }

    fun start(context: Context) {
        val i = Intent(context, OverlayService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(i)
        } else {
            context.startService(i)
        }
    }

    fun stop(context: Context) {
        context.stopService(Intent(context, OverlayService::class.java))
    }
}
