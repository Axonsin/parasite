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
        require(id.matches(Regex("[a-f0-9]{32}"))) { "缺少捕获 ID，请刷新列表" }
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
                        check(result.ok && part.length() > 0) { result.text.ifBlank { "缩略图为空" } }
                        check(part.renameTo(image)) { "无法保存缩略图" }
                    } finally { part.delete(); active.remove(part.name) }
                }
                image.setLastModified(System.currentTimeMillis())
                return image
            } finally { active.remove(image.name); trimThumbnailCache(folder, active) }
        }
    }
}
