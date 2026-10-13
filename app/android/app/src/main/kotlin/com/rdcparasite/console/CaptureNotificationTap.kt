package com.rdcparasite.console

import android.content.Intent
import org.json.JSONObject

/** Main-thread handoff; the pending value also covers Flutter's cold-start subscription gap. */
object CaptureNotificationTap {
    const val EXTRA = "parasite_capture_notification"
    private var pending: Map<String, Any?>? = null
    val listeners = mutableSetOf<() -> Unit>()
    fun accept(intent: Intent?) {
        android.util.Log.i("ParasiteNotification", "notification_tap extra=${intent?.hasExtra(EXTRA)}")
        val text = intent?.getStringExtra(EXTRA) ?: return
        intent.removeExtra(EXTRA)
        val value = runCatching { JSONObject(text) }.getOrNull() ?: return
        val name = value.optString("name")
        if (!name.endsWith(".rdc") || name.contains('/') || name.contains('\n')) return
        pending = value.keys().asSequence().associateWith { value.opt(it).takeUnless { item -> item == JSONObject.NULL } }
        android.util.Log.i("ParasiteNotification", "notification_tap queued name=$name")
        listeners.toList().forEach { it() }
    }
    fun consume(): Map<String, Any?>? = pending.also {
        android.util.Log.i("ParasiteNotification", "notification_tap consumed=${it != null}")
        pending = null
    }
}
