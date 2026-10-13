package com.rdcparasite.console

/** Paths can change during collection; these fields preserve the original capture identity. */
data class CaptureNoticeIdentity(val name: String, val pkg: String, val origin: String, val size: Long?, val mtime: Long?) {
    fun matches(other: CaptureNoticeIdentity) = name == other.name && pkg == other.pkg && origin == other.origin &&
        (size == null || size == other.size) && (mtime == null || mtime == other.mtime)
}

internal fun isCaptureCommand(args: List<String>) = args.firstOrNull() == "trigger" || args.take(2) == listOf("target", "trigger")

class CaptureNoticeLedger {
    private val keys = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    fun claim(request: String, path: String) = keys.add("$request/$path")
}
