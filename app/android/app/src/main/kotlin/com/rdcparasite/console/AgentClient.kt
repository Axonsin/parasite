package com.rdcparasite.console

import android.content.Context
import android.os.SystemClock
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock

/** API 4 only. */
object AgentClient {
    val resultListeners = java.util.concurrent.CopyOnWriteArraySet<(Context, List<String>, Result) -> Unit>()
    fun publishResult(ctx: Context, args: List<String>, result: Result) {
        notifyAll(resultListeners, "AgentClient") { it(ctx.applicationContext, args, result) }
    }
    class Result(val code: Int, val stdout: String, val stderr: String) {
        val ok get() = code == 0
        val text get() = (stdout + if (stderr.isEmpty()) "" else "\n$stderr").trim()
    }
    private val queue = ReentrantLock(true)
    private var sessionReady = false
    private var protocolReady = false
    @Volatile private var needsStatus = false
    val statusProbeRequired get() = needsStatus
    private var triggerWait = 90L
    private var triggerMode = "auto"
    @Volatile private var liveSession = false
    @Volatile var liveTargetControl = false
        private set
    @Volatile var realtimeControl = false
        private set
    fun captureTimeout(mode: String? = null): Long =
        (triggerWait + 30 + if (!liveSession && (mode ?: triggerMode) == "auto") minOf(triggerWait, 30) else 0) * 1000
    fun exec(ctx: Context, cmd: String, timeoutMs: Long = 15000, startedAt: Long = SystemClock.elapsedRealtime(), onSent: (() -> Unit)? = null): Result =
        exec(ctx, cmd.trim().split(Regex("\\s+")), timeoutMs, startedAt, onSent)
    fun exec(ctx: Context, args: List<String>, timeoutMs: Long = 15000, startedAt: Long = SystemClock.elapsedRealtime(), onSent: (() -> Unit)? = null): Result {
        val result = execute(ctx, args, timeoutMs, startedAt, onSent)
        publishResult(ctx, args, result)
        return result
    }
    private fun execute(ctx: Context, args: List<String>, timeoutMs: Long, startedAt: Long, onSent: (() -> Unit)?): Result {
        if (args.isEmpty() || args.any { '\n' in it || '\r' in it }) return Result(-1,"",NativeStrings.t(ctx, Msg.agentArgsNewline))
        val budget = if (args.take(2) == listOf("target", "trigger")) maxOf(timeoutMs, captureTimeout("socket")) else if (args.first() == "trigger") maxOf(timeoutMs, captureTimeout(args.getOrNull(2))) else timeoutMs
        val started = startedAt
        var deadline = started + budget.coerceAtLeast(1000)
        if (RealtimeClient.eligible(args)) {
            val marker = RealtimeClient.marker(ctx)
            if (marker != null) {
                sessionReady = true // Keep the prepared token when slow commands follow realtime reads.
                protocolReady = true // The root marker has already verified API 4; no legacy token-rotating probe.
                realtimeControl = true
                liveTargetControl = true
                val fast = RealtimeClient.exec(ctx, args, deadline, marker, onSent)
                if (isStatus(args) && fast.ok) {
                    protocolReady = true
                    needsStatus = false
                    updateConfig(fast.stdout)
                    val control = RealtimeClient.exec(ctx, listOf("target", "status"), SystemClock.elapsedRealtime() + 2000, marker)
                    val status = JSONObject(fast.stdout)
                    if (control.ok) status.put("target_control", JSONObject(control.stdout))
                    val index = RealtimeClient.exec(ctx, listOf("capture", "index"), SystemClock.elapsedRealtime() + 2000, marker)
                    if (index.ok) status.put("captures", org.json.JSONArray(index.stdout))
                    return Result(0, status.toString(), "")
                }
                if (args.take(2) == listOf("target", "status") && fast.ok)
                    liveSession = runCatching { JSONObject(fast.stdout).optString("state", "") == "connected" }.getOrDefault(false)
                if (args != listOf("status") || fast.code != 3) return fast
            } else if (realtimeControl) return Result(-7,"",NativeStrings.t(ctx, Msg.agentRealtimeNotReady))
        }
        try {
            val remaining = deadline - SystemClock.elapsedRealtime()
            if (remaining <= 0 || !queue.tryLock(remaining, TimeUnit.MILLISECONDS)) return Result(-2,"",NativeStrings.t(ctx, Msg.agentQueueTimeout))
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt(); return Result(-4,"",NativeStrings.t(ctx, Msg.agentInterrupted))
        }
        try {
            val readOnly = args.first() in listOf("status", "log", "about", "overview") || args.take(2) in listOf(listOf("target", "status"), listOf("target", "list"), listOf("repair", "status"))
            if (needsStatus && !readOnly) return Result(-6,"",NativeStrings.t(ctx, Msg.agentNeedsStatus))
            if (!protocolReady) {
                val probe = request(ctx, listOf("status"), deadline)
                if (!probe.ok) return probe
                protocolReady = true
                updateConfig(probe.stdout)
                if (args.take(2) == listOf("target", "trigger")) deadline = started + maxOf(timeoutMs, captureTimeout("socket"))
                if (args.first() == "trigger") deadline = started + maxOf(timeoutMs, captureTimeout(args.getOrNull(2)))
                if (args.first() == "status") { needsStatus = false; return probe }
            }
            if (args.first() == "target" && !liveTargetControl) return Result(-5, "", NativeStrings.t(ctx, Msg.agentRealtimeDown))
            val response = request(ctx,args,deadline)
            if (response.ok && args.first() == "status") updateConfig(response.stdout)
            if (args.take(2) == listOf("target", "status") && response.ok) liveSession = runCatching { JSONObject(response.stdout).optString("state", "") == "connected" }.getOrDefault(false)
            if (response.code < 0 && !readOnly) { protocolReady = false; needsStatus = true }
            else if (args.first() == "status" && response.ok) needsStatus = false
            return response
        } finally { queue.unlock() }
    }
    private fun updateConfig(body: String) {
        runCatching {
            val status = JSONObject(body)
            liveSession = status.optJSONObject("target_control")?.optString("state", "") == "connected"
            val cfg = status.optJSONObject("config") ?: return
            triggerWait = cfg.optLong("trigger_wait",90).coerceIn(1,600)
            triggerMode = status.optJSONObject("layer_selection")?.optString("effective_trigger_mode", cfg.optString("trigger_mode","auto")) ?: cfg.optString("trigger_mode","auto")
        }
    }
    private fun request(ctx: Context, args: List<String>, deadline: Long): Result {
        if (SystemClock.elapsedRealtime() >= deadline) return Result(-2,"",NativeStrings.t(ctx, Msg.agentDeadline))
        val dir=ctx.filesDir
        val req=File(dir,"parasite_req"); val res=File(dir,"parasite_res")
        val tokenFile=File(dir,"parasite_token"); val id=UUID.randomUUID().toString()
        var token=""
        try {
            if (!sessionReady || !tokenFile.exists() || tokenFile.length()==0L)
                tokenFile.writeText(UUID.randomUUID().toString().replace("-",""))
            sessionReady=true; token=tokenFile.readText().trim()
            val headers = listOf("@protocol=4","@request=$id")
            val pending=File(dir,"parasite_req.tmp")
            pending.writeText((listOf(token)+headers+args).joinToString("\n")+"\n")
            res.delete(); check(pending.renameTo(req)) { NativeStrings.t(ctx, Msg.agentSubmitFailed) }
            while (SystemClock.elapsedRealtime()<deadline) {
                Thread.sleep(minOf(100L, (deadline-SystemClock.elapsedRealtime()).coerceAtLeast(1)))
                if (!res.exists() || res.length()==0L) continue
                val reply=res.readText().split('\n')
                if (reply.firstOrNull()!=token) continue
                if (reply.getOrNull(1)!="@protocol=4" || reply.getOrNull(2)!="@request=$id") continue
                val code=reply.getOrNull(3)?.trim()?.toIntOrNull() ?: return Result(-3,"",NativeStrings.t(ctx, Msg.agentBadResponse))
                val body=reply.drop(4).joinToString("\n").trim()
                res.delete(); return Result(code,body,"")
            }
            return Result(-2,"",NativeStrings.t(ctx, Msg.agentTimeout))
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt(); return Result(-4,"",NativeStrings.t(ctx, Msg.agentInterruptedAfterSubmit))
        } catch (e: Exception) { return Result(-1,"",e.message ?: e.toString()) }
        finally {
            runCatching {
                if (req.exists()) {
                    val own=req.readText()
                    if (own.contains("@request=$id\n")) req.delete()
                }
            }
        }
    }
}
