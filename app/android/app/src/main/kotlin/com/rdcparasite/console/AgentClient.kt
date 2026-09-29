package com.rdcparasite.console

import android.content.Context
import java.io.File

/**
 * Client for the module's root-side agent (module/bin/rdoc-agent.sh).
 *
 * Why not su: on this ROM the KernelSU su binary is not reachable from an app process at all
 * (susfs try_umount removes the KSU mount from the app's mount namespace, so /system/bin/su is
 * ENOENT for an app uid). The module therefore serves privileged commands itself, through two files
 * in this app's private directory - the app needs no permission, no root, and no visible su request.
 *
 * Protocol (see rdoc-agent.sh): request = token, command, one argument per line; response = token,
 * exit code, output. The agent unlinks the request before running it, so a command runs exactly once.
 */
object AgentClient {

    class Result(val code: Int, val stdout: String, val stderr: String) {
        val ok get() = code == 0
        val text get() = (stdout + if (stderr.isEmpty()) "" else "\n$stderr").trim()
    }

    private fun files(ctx: Context): File = ctx.filesDir.absoluteFile

    /** Random token created once; the agent refuses requests that do not echo it. */
    private fun token(ctx: Context): String {
        val f = File(files(ctx), "parasite_token")
        if (!f.exists() || f.length() == 0L) {
            val bytes = ByteArray(16)
            java.security.SecureRandom().nextBytes(bytes)
            f.writeText(bytes.joinToString("") { "%02x".format(it) })
        }
        return f.readText().trim()
    }

    /** Runs a module command, e.g. "status" or "trigger 1 prop" (rdoc.sh is prepended by the agent). */
    fun exec(ctx: Context, cmd: String, timeoutMs: Long = 15000): Result {
        val parts = cmd.trim().split(Regex("\\s+"))
        return request(ctx, parts, timeoutMs)
    }

    /** Runs a one-line shell script as root, for things rdoc.sh has no command for. */
    fun shell(ctx: Context, script: String, timeoutMs: Long = 15000): Result {
        val oneLine = script.replace('\n', ' ').trim()
        return request(ctx, listOf("shell", oneLine), timeoutMs)
    }

    private fun request(ctx: Context, parts: List<String>, timeoutMs: Long): Result {
        val dir = files(ctx)
        val req = File(dir, "parasite_req")
        val res = File(dir, "parasite_res")
        return try {
            res.delete()
            // the trailing newline matters: the agent reads the arguments line by line and read()
            // drops a final partial line that has no newline after it
            req.writeText((listOf(token(ctx)) + parts).joinToString("\n") + "\n")

            val deadline = System.currentTimeMillis() + timeoutMs
            var text: String? = null
            while (System.currentTimeMillis() < deadline) {
                Thread.sleep(120)
                if (res.exists() && res.length() > 0) {
                    val t = res.readText()
                    if (t.isNotBlank()) {
                        text = t
                        break
                    }
                }
            }

            if (text.isNullOrBlank()) {
                req.delete()
                return Result(
                    -2, "",
                    "模块的 root 代理没有响应（${timeoutMs / 1000}s 超时）。\n" +
                        "在模块的 WebUI 或 action 里执行一次「启动代理」，或确认配置里 agent=1。"
                )
            }

            val lines = text.split("\n")
            val code = lines.getOrNull(1)?.trim()?.toIntOrNull() ?: -3
            val body = lines.drop(2).joinToString("\n").trim()
            res.delete()
            Result(code, body, "")
        } catch (e: Exception) {
            Result(-1, "", e.message ?: e.toString())
        }
    }
}
