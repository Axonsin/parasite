package com.rdcparasite.console

import android.content.Context
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/** Both notification workers and Flutter tiles use the same per-capture writer. */
object ThumbnailCache {
    private val locks = ConcurrentHashMap<String, Any>()
    private val active = ConcurrentHashMap.newKeySet<String>()
    fun invalidate(ctx: Context, id: String) {
        require(id.matches(Regex("[a-f0-9]{32}")))
        synchronized(locks.computeIfAbsent(id) { Any() }) {
            File(ctx.filesDir, "captures/thumbs/$id.jpg").delete()
        }
    }
    fun get(ctx: Context, id: String): File {
        require(id.matches(Regex("[a-f0-9]{32}"))) { NativeStrings.t(ctx, Msg.thumbnailMissingId) }
        // Retain locks for the process lifetime: removing a lock can race a waiting reader.
        synchronized(locks.computeIfAbsent(id) { Any() }) {
            val folder = File(ctx.filesDir, "captures/thumbs").apply { check(mkdirs() || isDirectory) }
            val image = File(folder, "$id.jpg")
            active.add(image.name)
            try {
                if (!image.isFile || image.length() == 0L) {
                    val part = File(folder, "$id.part.jpg")
                    active.add(part.name)
                    part.delete()
                    try {
                        check(part.createNewFile())
                        val result = AgentClient.exec(ctx, listOf("capture", "thumbnail", id, part.absolutePath), 30000)
                        check(result.ok && part.length() > 0) { result.text.ifBlank { NativeStrings.t(ctx, Msg.thumbnailEmpty) } }
                        check(part.renameTo(image)) { NativeStrings.t(ctx, Msg.thumbnailSaveFailed) }
                    } finally { part.delete(); active.remove(part.name) }
                }
                image.setLastModified(System.currentTimeMillis())
                return image
            } finally { active.remove(image.name); trimThumbnailCache(folder, active) }
        }
    }
}
