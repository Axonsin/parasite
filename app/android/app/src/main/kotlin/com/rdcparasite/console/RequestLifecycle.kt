package com.rdcparasite.console

/** Owns the pre-29 document picker slot, including failures before an Activity is launched. */
class PendingLaunch<T> {
    private var pending: T? = null
    @Synchronized fun launch(value: T, start: () -> Unit): Boolean {
        if (pending != null) return false
        pending = value
        try { start() } catch (error: Exception) { pending = null; throw error }
        return true
    }
    @Synchronized fun take(): T? = pending.also { pending = null }
}

/** Main-thread service queue; an old start can never stop or replace a newer transfer. */
class ExportRequestQueue {
    data class Request(val id: String, val startId: Int)
    private val pending = LinkedHashMap<String, Int>()
    var active: Request? = null
        private set
    private var latestStartId = 0
    fun observe(startId: Int) { latestStartId = startId }
    fun offer(id: String, startId: Int) {
        observe(startId)
        if (active?.id != id) pending[id] = startId
    }
    fun next(): Request? {
        if (active != null) return null
        val entry = pending.entries.firstOrNull() ?: return null
        pending.remove(entry.key)
        return Request(entry.key, entry.value).also { active = it }
    }
    fun finish(id: String): Boolean {
        if (active?.id != id) return false
        active = null
        return true
    }
    fun idleStartId(): Int? = if (active == null && pending.isEmpty()) latestStartId else null
}
/** Window attachment failure must restore an entry point or terminate the service. */
internal fun attachPanelSafely(attach: () -> Unit, failed: (Exception) -> Unit,
                              restoreBubble: () -> Boolean, stop: () -> Unit): Boolean {
    try { attach(); return true }
    catch (e: Exception) {
        failed(e)
        if (!restoreBubble()) stop()
        return false
    }
}

internal fun trimThumbnailCache(folder: java.io.File, active: Set<String>,
                                limit: Long = 256L * 1024 * 1024) {
    val files = folder.listFiles().orEmpty().filter { it.extension == "jpg" }.sortedBy { it.lastModified() }
    var total = files.sumOf { it.length() }
    for (file in files) {
        if (total <= limit) break
        if (file.name in active) continue
        val size = file.length()
        if (file.delete()) total -= size
    }
}
