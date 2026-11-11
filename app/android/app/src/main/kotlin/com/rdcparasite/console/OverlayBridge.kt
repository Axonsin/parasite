package com.rdcparasite.console

import android.content.Context
import android.content.Intent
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
    val controlListeners = mutableSetOf<(Map<String, Any>) -> Unit>()
    fun publishControl(operation: String, result: AgentClient.Result) {
        val event = mapOf("operation" to operation, "code" to result.code,
            "stdout" to result.stdout, "stderr" to result.stderr)
        notifyAll(controlListeners.toList(), "OverlayBridge") { it(event) }
    }
    fun publishRunning(running: Boolean) {
        notifyAll(runningListeners.toList(), "OverlayBridge") { it(running) }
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

    /**
     * [context] only supplies the app language: the summary is recomputed from the shared snapshot,
     * so it follows a language change on the next render.
     */
    fun stateSummary(context: Context): CharSequence {
        return try {
            val j = JSONObject(lastStatusJson.ifBlank { "{}" })
            val armed = j.optBoolean("armed", false)
            val targets = j.optJSONArray("targets")
            val active = j.optJSONObject("config")?.optString("active_target") ?: ""
            val target = targets.objects().firstOrNull { it.optString("package") == active }
                ?: targets?.optJSONObject(0)
            val pkg = target?.optString("package") ?: runCatching { JSONObject(liveTargetJson).optString("package") }.getOrDefault("")
                .ifBlank { NativeStrings.t(context, Msg.bridgeTargetUnknown) }
            val captures = j.optJSONArray("captures")
            val caps = captures.objects().count { item ->
                val owner = item.optString("package")
                owner.isEmpty() || owner == pkg
            }
            val control = if (liveTargetJson.isNotEmpty()) JSONObject(liveTargetJson) else j.optJSONObject("target_control")
            val connected = control?.optString("state") == "connected" && !control.optBoolean("target_frozen")
            val connection = if (control?.optBoolean("target_frozen") == true)
                NativeStrings.t(context, Msg.bridgeFrozen, control.optInt("pid"))
            else when (control?.optString("state")) {
                "connected" -> NativeStrings.t(context, Msg.bridgeConnected, control.optInt("pid"))
                "connecting" -> NativeStrings.t(context, Msg.bridgeConnecting)
                "busy" -> NativeStrings.t(context, Msg.bridgeBusy,
                    control.optString("client", NativeStrings.t(context, Msg.commonOtherClient)))
                "error" -> NativeStrings.t(context, Msg.bridgeStatusReadFailed)
                else -> control?.optString("message").orEmpty().ifBlank { NativeStrings.t(context, Msg.bridgeDisconnected) }
            }
            val apis = control?.optJSONArray("apis")
            val apiText = apis.objects().joinToString(" · ") { api ->
                val state = if (!api.optBoolean("supported")) NativeStrings.t(context, Msg.bridgeApiUnsupported)
                    else if (api.optBoolean("presenting")) "Presenting"
                    else NativeStrings.t(context, Msg.bridgeApiNotPresenting)
                "${api.optString("name")} ($state)" + api.optString("supportMessage").let { msg -> if (msg.isEmpty()) "" else ": $msg" }
            }.ifEmpty { NativeStrings.t(context, Msg.bridgeWaitingApis) }
            val count = if (control == null || control.isNull("windows")) NativeStrings.t(context, Msg.bridgeWaitingReport)
                else control.optInt("windows").toString()
            val selection = j.optJSONObject("layer_selection")
            val deployments = selection?.optJSONArray("deployments")
            val actual = deployments.objects().firstOrNull { it.optString("target") == pkg }
            val unknownSource = NativeStrings.t(context, Msg.bridgeSourceUnknown)
            val source = actual?.optString("source") ?: selection?.optString("source", unknownSource) ?: unknownSource
            val armedText = if (!j.has("armed")) NativeStrings.t(context, Msg.bridgeArmedUnknown)
                else if (armed) NativeStrings.t(context, Msg.bridgeArmed)
                else NativeStrings.t(context, Msg.bridgeDisarmed)
            val stamp = if (liveUpdatedAt == 0L) NativeStrings.t(context, Msg.bridgeUnknown)
                else java.text.SimpleDateFormat("HH:mm:ss", java.util.Locale.getDefault()).format(java.util.Date(liveUpdatedAt))
            val freshText = NativeStrings.t(context, Msg.bridgeUpdatedAt, stamp) +
                if (statusReadError.isEmpty()) "" else NativeStrings.t(context, Msg.bridgeReadErrorKept, statusReadError)
            val summary = NativeStrings.t(context, Msg.bridgeSummary,
                source, armedText, pkg, connection, count, apiText, caps, freshText)
            statusWithDot(summary, Color.parseColor(if (connected && statusReadError.isEmpty()) "#69DB8C" else "#FFCA70"))
        } catch (e: Exception) {
            statusWithDot(NativeStrings.t(context, Msg.bridgeParseFailed), Color.LTGRAY)
        }
    }

    fun start(context: Context) {
        context.startForegroundService(Intent(context, OverlayService::class.java))
    }

    fun stop(context: Context) {
        context.stopService(Intent(context, OverlayService::class.java))
    }
}
