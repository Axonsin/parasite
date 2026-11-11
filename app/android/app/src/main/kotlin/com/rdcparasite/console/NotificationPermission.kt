package com.rdcparasite.console

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

class NotificationPermission(private val activity: Activity) {
    companion object { const val REQUEST = 7301 }
    private var pending: MethodChannel.Result? = null
    fun dispose() { pending = null }
    fun state(): Map<String, Any> {
        val manager = activity.getSystemService(NotificationManager::class.java)
        val granted = Build.VERSION.SDK_INT < 33 ||
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        val channel = manager.getNotificationChannel(OverlayService.CHANNEL_ID)
        val exports = manager.getNotificationChannel("exports")
        val captures = manager.getNotificationChannel(CaptureNotifications.CHANNEL)
        return mapOf("granted" to granted, "enabled" to manager.areNotificationsEnabled(),
            "overlayChannelEnabled" to (channel == null || channel.importance != NotificationManager.IMPORTANCE_NONE),
            "exportChannelEnabled" to (exports == null || exports.importance != NotificationManager.IMPORTANCE_NONE),
            "captureChannelEnabled" to (captures == null || captures.importance != NotificationManager.IMPORTANCE_NONE))
    }
    fun request(result: MethodChannel.Result, force: Boolean) {
        val preferences = activity.getSharedPreferences("permissions", 0)
        if (Build.VERSION.SDK_INT < 33 || state()["granted"] == true ||
            (!force && preferences.getBoolean("notificationAsked", false))) {
            result.success(state()); return
        }
        if (pending != null) { result.error("BUSY", NativeStrings.t(activity, Msg.notificationPermissionBusy), null); return }
        pending = result
        preferences.edit().putBoolean("notificationAsked", true).apply()
        try { activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST) }
        catch (e: Exception) { pending = null; result.error("PERMISSION", e.message, null) }
    }
    fun completed(request: Int): Boolean {
        if (request != REQUEST) return false
        pending?.success(state()); pending = null; return true
    }
    fun openSettings() {
        activity.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
    }
}
