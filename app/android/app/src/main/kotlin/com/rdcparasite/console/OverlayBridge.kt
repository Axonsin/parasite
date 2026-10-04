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
 * a singleton is enough - the overlay does its own `su` calls and this only carries the last status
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

    /** Why the last start failed (e.g. a SecurityException from addView), shown by the app. */
    @Volatile
    var lastError: String = ""

    /** Compact one-liner for the overlay header, derived from the last `rdoc.sh status` snapshot. */
    private fun statusWithDot(text: String, color: Int): CharSequence =
        SpannableString("● $text").apply {
            setSpan(ForegroundColorSpan(color), 0, 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }

    fun stateSummary(): CharSequence {
        if (lastStatusJson.isBlank()) return statusWithDot("读取状态…", Color.LTGRAY)
        return try {
            val j = JSONObject(lastStatusJson)
            val armed = j.optBoolean("armed", false)
            val targets = j.optJSONArray("targets")
            val active = j.optJSONObject("config")?.optString("active_target") ?: ""
            val target = (0 until (targets?.length() ?: 0)).map { targets!!.getJSONObject(it) }
                .firstOrNull { it.optString("package") == active } ?: targets?.optJSONObject(0)
            val pkg = target?.optString("package") ?: "未选择目标"
            val pid = target?.optString("pid") ?: ""
            val captures = j.optJSONArray("captures")
            val caps = (0 until (captures?.length() ?: 0)).count {
                val owner = captures!!.getJSONObject(it).optString("package")
                owner.isEmpty() || owner == pkg
            }
            val mode = j.optJSONObject("config")?.optString("trigger_mode") ?: "?"
            val propOk = j.optJSONObject("layer")?.optBoolean("prop_trigger", false) ?: false
            val summary = "${if (armed) "已武装" else "未武装"}  $pkg" +
                (if (pid.isNotBlank()) "  (pid $pid)" else "") +
                "\n产物 $caps · 触发 $mode${if (propOk) "" else "（无属性触发）"}"
            statusWithDot(summary, Color.parseColor(if (armed) "#69DB8C" else "#FF7875"))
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
