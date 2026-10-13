package com.rdcparasite.console

import android.content.Context
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/** One log reader for the Activity and overlay; subscribers never start a second polling loop. */
object RuntimeLogs {
    private val io = Executors.newSingleThreadScheduledExecutor()
    private val listeners = linkedMapOf<Any, (String) -> Unit>()
    private var task: ScheduledFuture<*>? = null
    private val seen = LinkedHashSet<String>()
    @Synchronized fun subscribe(ctx: Context, key: Any, listener: (String) -> Unit) {
        listeners[key] = listener
        seen.toList().takeLast(300).forEach(listener)
        if (task != null) return
        val app = ctx.applicationContext
        task = io.scheduleWithFixedDelay({
            val reply = AgentClient.exec(app, listOf("log", "300"), 3000)
            if (reply.ok) synchronized(this) {
                reply.stdout.lineSequence().filter { it.isNotBlank() }.forEach { line ->
                    if (seen.add(line)) notifyAll(listeners.values.toList(), "RuntimeLogs") { it(line) }
                }
                while (seen.size > 4000) seen.remove(seen.first())
            }
        }, 0, 1, TimeUnit.SECONDS)
    }
    @Synchronized fun unsubscribe(key: Any) {
        listeners.remove(key)
        if (listeners.isEmpty()) { task?.cancel(true); task = null }
    }
}
