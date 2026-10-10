package com.rdcparasite.console

import android.content.Context
import android.util.AtomicFile
import android.os.SystemClock
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/** Independent file IO: a long agent capture cannot block renewal or service destruction. */
object TargetLease {
    private val io = Executors.newSingleThreadScheduledExecutor()
    @Volatile private var owner = ""
    private var renewal: ScheduledFuture<*>? = null
    @Synchronized fun start(ctx: Context): String {
        val value = UUID.randomUUID().toString()
        owner = value
        val file = File(ctx.applicationContext.filesDir, "parasite_target_lease")
        renewal?.cancel(false)
        renewal = io.scheduleAtFixedRate({ if (owner == value) publish(file, value) }, 0, 5, TimeUnit.SECONDS)
        return value
    }
    @Synchronized fun stop(ctx: Context, expected: String) {
        if (owner != expected) return
        owner = ""; renewal?.cancel(false); renewal = null
        val file = File(ctx.applicationContext.filesDir, "parasite_target_lease")
        io.execute { if (owner.isEmpty()) publish(file, "released") }
    }
    @Synchronized fun renew(ctx: Context) {
        if (owner.isNotEmpty()) publish(File(ctx.applicationContext.filesDir, "parasite_target_lease"), owner)
    }
    private fun publish(file: File, value: String) {
        val atomic = AtomicFile(file)
        var stream: java.io.FileOutputStream? = null
        try {
            stream = atomic.startWrite(); stream.write((value + "\n" + SystemClock.elapsedRealtime() + "\n").toByteArray())
            atomic.finishWrite(stream)
        } catch (_: Exception) { stream?.let { atomic.failWrite(it) } }
    }
}
