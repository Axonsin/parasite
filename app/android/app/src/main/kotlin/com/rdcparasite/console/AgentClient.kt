package com.rdcparasite.console

import android.content.Context
import android.os.SystemClock
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.locks.ReentrantLock

/** One fair queue for all app/overlay/log requests. API 2 starts with the legacy handshake. */
object AgentClient {
    class Result(val code: Int, val stdout: String, val stderr: String) {
        val ok get() = code == 0
        val text get() = (stdout + if (stderr.isEmpty()) "" else "\n$stderr").trim()
    }
    private val queue = ReentrantLock(true)
    private var correlated = false
    private var sessionReady = false
    fun exec(ctx: Context, cmd: String, timeoutMs: Long = 15000): Result =
        exec(ctx, cmd.trim().split(Regex("\\s+")), timeoutMs)
    fun exec(ctx: Context, args: List<String>, timeoutMs: Long = 15000): Result {
        try { queue.lockInterruptibly() }
        catch (_: InterruptedException) { Thread.currentThread().interrupt(); return Result(-4, "", "等待已中断，尚未提交请求") }
        try { return request(ctx, args, timeoutMs) }
        finally { queue.unlock() }
    }
    fun shell(ctx: Context, script: String, timeoutMs: Long = 15000): Result =
        exec(ctx, listOf("shell", script.replace('\n', ' ').trim()), timeoutMs)

    private fun request(ctx: Context, args: List<String>, timeoutMs: Long): Result {
        if (args.isEmpty() || args.any { '\n' in it || '\r' in it })
            return Result(-1, "", "请求参数不能含换行")
        val dir = ctx.filesDir
        val req = File(dir, "parasite_req")
        val res = File(dir, "parasite_res")
        val tokenFile = File(dir, "parasite_token")
        val id = UUID.randomUUID().toString()
        val useId = correlated
        return try {
            // A new App process must not consume a reply from its previous process,
            // including while a persistent export service is recovering.
            if (!sessionReady || !tokenFile.exists() || tokenFile.length() == 0L)
                tokenFile.writeText(UUID.randomUUID().toString().replace("-", ""))
            sessionReady = true
            val token = tokenFile.readText().trim()
            val lines = listOf(token) + (if (useId) listOf("@request=$id") else emptyList()) + args
            val pending = File(dir, "parasite_req.tmp")
            pending.writeText(lines.joinToString("\n") + "\n")
            res.delete()
            check(pending.renameTo(req)) { "无法提交代理请求" }
            Log.i("ParasiteAgent", "request $id ${args.first()}")
            val deadline = SystemClock.elapsedRealtime() + timeoutMs.coerceAtLeast(1000)
            while (SystemClock.elapsedRealtime() < deadline) {
                Thread.sleep(100)
                if (!res.exists() || res.length() == 0L) continue
                val reply = res.readText().split('\n')
                if (reply.firstOrNull() != token) continue
                if (useId && reply.getOrNull(1) != "@request=$id") continue
                if (!useId && reply.getOrNull(1)?.startsWith("@request=") == true) continue
                val codeIndex = if (useId) 2 else 1
                val code = reply.getOrNull(codeIndex)?.trim()?.toIntOrNull()
                    ?: return Result(-3, "", "代理响应格式错误")
                val body = reply.drop(codeIndex + 1).joinToString("\n").trim()
                res.delete()
                if (args.first() == "status" && code == 0)
                    correlated = runCatching { JSONObject(body).optInt("api") >= 3 }.getOrDefault(false)
                Log.i("ParasiteAgent", "response $id exit=$code")
                return Result(code, body, "")
            }
            // A timed-out command may already be executing. Never retry a mutating operation.
            if (req.exists() && (!useId || req.readText().contains("@request=$id\n"))) req.delete()
            // Legacy replies carry no ID: rotate the token so a late reply cannot satisfy
            // the next request. API 3 continues to reject late replies by request ID.
            if (!useId) tokenFile.writeText(UUID.randomUUID().toString().replace("-", ""))
            Result(-2, "", "代理请求 $id 超时；操作可能仍在执行，未自动重试。请刷新状态确认；代理未运行时从模块 WebUI/action 启动。")
        } catch (_: InterruptedException) {
            if (req.exists() && (!useId || req.readText().contains("@request=$id\n"))) req.delete()
            if (!useId) tokenFile.writeText(UUID.randomUUID().toString().replace("-", ""))
            Thread.currentThread().interrupt()
            Result(-4, "", "等待已中断；已提交操作未自动重试")
        } catch (e: Exception) {
            Result(-1, "", e.message ?: e.toString())
        }
    }
}
