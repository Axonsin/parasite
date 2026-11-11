package com.rdcparasite.console

import android.content.Context
import android.os.SystemClock
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Each request has its own files. No slow agent lock is acquired here. */
object RealtimeClient {
    private val unconfirmed = ConcurrentHashMap<String, Pair<Context, Long>>()
    private val unconfirmedArgs = ConcurrentHashMap<String, List<String>>()
    private val observer = Executors.newSingleThreadScheduledExecutor { task -> Thread(task, "parasite-results").apply { isDaemon = true } }
    init {
        observer.scheduleWithFixedDelay({
            unconfirmed.entries.toList().forEach { (id, pending) ->
                if (SystemClock.elapsedRealtime() - pending.second > 600000) { unconfirmed.remove(id); unconfirmedArgs.remove(id); return@forEach }
                val current = marker(pending.first) ?: return@forEach
                val result = exec(pending.first, listOf("target", "query", id), SystemClock.elapsedRealtime() + 2000, current)
                if (result.code == 0 || (result.code > 0 && !result.text.contains("未确认") && !result.text.contains("未取得"))) {
                    unconfirmed.remove(id)
                    unconfirmedArgs.remove(id)?.let { AgentClient.publishResult(pending.first, it, result) }
                    val message = runCatching { JSONObject(result.stdout).optString("message", result.text) }.getOrDefault(result.text)
                    notifyAll(progressListeners, "RealtimeClient") { it(id, NativeStrings.t(pending.first, Msg.realtimeResultConfirmed, message)) }
                    val folder = File(pending.first.filesDir, "parasite_realtime")
                    listOf("req", "res", "sent", "accepted").forEach { File(folder, "$id.$it").delete() }
                }
            }
        }, 1, 1, TimeUnit.SECONDS)
    }
    val progressListeners = CopyOnWriteArraySet<(String, String) -> Unit>()
    @Synchronized fun prepare(ctx: Context): String {
        val token = File(ctx.filesDir, "parasite_token")
        if (!token.exists() || token.length() == 0L) token.writeText(UUID.randomUUID().toString().replace("-", ""))
        File(ctx.filesDir, "parasite_realtime").mkdirs()
        return token.readText().trim()
    }
    fun marker(ctx: Context): JSONObject? = runCatching {
        prepare(ctx)
        val value = JSONObject(File(ctx.filesDir, "parasite_realtime_ready").readText())
        val age = SystemClock.elapsedRealtime() - value.optLong("elapsed_ms", 0)
        value.takeIf { age in 0..3500 && it.optInt("api") == 4 && it.optString("instance", "").isNotEmpty() }
    }.getOrNull()
    fun eligible(args: List<String>) = args.firstOrNull() in listOf("target", "log") || args == listOf("status") ||
        args.take(2) in listOf(listOf("capture", "sync-start"), listOf("capture", "sync-status"), listOf("capture", "index"))

    fun exec(ctx: Context, args: List<String>, deadline: Long, marker: JSONObject, onSent: (() -> Unit)? = null): AgentClient.Result {
        val id = UUID.randomUUID().toString()
        val folder = File(ctx.filesDir, "parasite_realtime")
        val token = prepare(ctx)
        val instance = marker.optString("instance", "")
        val req = File(folder, "$id.req")
        val res = File(folder, "$id.res")
        val sent = File(folder, "$id.sent")
        val submitted = SystemClock.elapsedRealtime()
        val mutation = args.take(2) in listOf(listOf("target", "connect"), listOf("target", "trigger"), listOf("target", "cycle"), listOf("target", "release"), listOf("capture", "sync-start"))
        var didSubmit = false
        var confirmed = false
        var accepted = false
        var notified = false
        try {
            if (submitted >= deadline) return AgentClient.Result(-2, "", NativeStrings.t(ctx, Msg.realtimeDeadline))
            val pending = File(folder, "$id.tmp")
            pending.writeText((listOf(token, "@protocol=4", "@request=$id", "@deadline=${minOf(deadline, submitted + 5000)}", "@instance=$instance") + args).joinToString("\n") + "\n")
            check(pending.renameTo(req)) { NativeStrings.t(ctx, Msg.realtimeSubmitFailed) }
            didSubmit = true
            if (mutation) notifyAll(progressListeners, "RealtimeClient") { it(id, NativeStrings.t(ctx, Msg.realtimeSubmitting)) }
            while (SystemClock.elapsedRealtime() < deadline) {
                if (mutation && !accepted && File(folder, "$id.accepted").isFile) {
                    accepted = true
                    notifyAll(progressListeners, "RealtimeClient") { it(id, NativeStrings.t(ctx, Msg.realtimeAccepted)) }
                }
                if (!notified && sent.isFile) {
                    notified = true
                    onSent?.invoke()
                    if (mutation) notifyAll(progressListeners, "RealtimeClient") { it(id, NativeStrings.t(ctx, Msg.realtimeSent)) }
                }
                if (res.isFile) {
                    val lines = res.readText().split('\n')
                    if (lines.take(3) == listOf(token, "@protocol=4", "@request=$id")) {
                        val code = lines.getOrNull(3)?.trim()?.toIntOrNull() ?: return AgentClient.Result(-3, "", NativeStrings.t(ctx, Msg.realtimeBadResponse, id))
                        confirmed = true
                        return AgentClient.Result(code, lines.drop(4).joinToString("\n").trim(), "")
                    }
                }
                Thread.sleep(10)
            }
            // Keep the receipt/result for diagnosis; never submit this operation a second time.
            return AgentClient.Result(-2, "", NativeStrings.t(ctx, Msg.realtimeUnconfirmed, id))
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            return AgentClient.Result(-4, "", NativeStrings.t(ctx, Msg.realtimeInterrupted, id))
        } catch (e: Exception) {
            return AgentClient.Result(-1, "", NativeStrings.t(ctx, Msg.realtimeFailure, e.message, id))
        } finally {
            // Read failures cannot masquerade as an operation or create endless result queries.
            if (mutation && didSubmit && !confirmed) {
                unconfirmedArgs[id] = args.toList()
                unconfirmed[id] = ctx.applicationContext to submitted
            }
            if (confirmed || !mutation) { req.delete(); res.delete(); sent.delete(); File(folder, "$id.accepted").delete() }
            File(folder, "$id.tmp").delete()
        }
    }
}
