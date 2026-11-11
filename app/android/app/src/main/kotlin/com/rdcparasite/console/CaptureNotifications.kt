package com.rdcparasite.console

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

object CaptureNotifications {
    const val CHANNEL = "capture_completed"
    private const val ID = 4100
    private const val EXPORT_CHANNEL = "exports"
    private val worker = Executors.newSingleThreadScheduledExecutor { r -> Thread(r, "parasite-capture-notices").apply { isDaemon = true } }
    private val submitted = CaptureNoticeLedger()
    private var initialized = false
    @Synchronized fun initialize(context: Context) {
        val ctx = context.applicationContext
        refreshChannels(ctx)
        if (initialized) return
        initialized = true
        AgentClient.resultListeners.add { _, args, result ->
            if (!isCaptureCommand(args) || !result.ok) return@add
            val receipt = result.stdout.lineSequence().mapNotNull { line -> runCatching { JSONObject(line) }.getOrNull() }
                .firstOrNull { it.has("captures") || it.optString("capture").endsWith(".rdc") } ?: return@add
            if (receipt.optInt("code", 0) != 0) return@add
            val files = receipt.optJSONArray("captures") ?: JSONArray().apply {
                val path = receipt.optString("capture")
                val match = Regex("/Android/(media|data)/([^/]+)/files/RenderDoc/").find(path)
                if (match != null) put(JSONObject().put("path", path).put("name", path.substringAfterLast('/'))
                    .put("package", match.groupValues[2]).put("origin", match.groupValues[1]))
            }
            val request = receipt.optString("request_id").ifBlank { receipt.optString("capture") }
            val deadline = SystemClock.elapsedRealtime() + 60000
            for (i in 0 until minOf(files.length(), 10)) {
                val file = files.optJSONObject(i) ?: continue
                val name = file.optString("name")
                if (!name.endsWith(".rdc") || name.contains('/') || name.contains('\n') || file.optString("package").isBlank()) continue
                val key = "$request/${file.optString("path", name)}"
                if (!submitted.claim(request, file.optString("path", name))) continue
                worker.execute {
                    runCatching { deliver(ctx, file, key, deadline) }.onFailure { Log.w("ParasiteNotification", "Cannot deliver capture notice", it) }
                }
            }
        }
    }
    /**
     * Creates (and renames) the native notification channels in the language [AppLocale] resolves.
     * Called on start and after every successful language change, so the channel list in system
     * settings follows the app language.
     */
    @Synchronized fun refreshChannels(context: Context) {
        val ctx = context.applicationContext
        val manager = ctx.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, NativeStrings.t(ctx, Msg.captureChannelName), NotificationManager.IMPORTANCE_HIGH).apply {
                description = NativeStrings.t(ctx, Msg.captureChannelDescription)
                enableVibration(true)
            })
        // The overlay and export channels belong to their services; rename them only when they
        // already exist so this does not announce channels the user never saw.
        refreshExistingChannel(ctx, manager, OverlayService.CHANNEL_ID, Msg.overlayChannelName, Msg.overlayChannelDescription)
        refreshExistingChannel(ctx, manager, EXPORT_CHANNEL, Msg.exportChannelName, null)
    }

    private fun refreshExistingChannel(ctx: Context, manager: NotificationManager, id: String, name: Msg, descriptionKey: Msg?) {
        val existing = manager.getNotificationChannel(id) ?: return
        manager.createNotificationChannel(NotificationChannel(id, NativeStrings.t(ctx, name), existing.importance).apply {
            descriptionKey?.let { description = NativeStrings.t(ctx, it) }
        })
    }

    private fun enabled(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 && ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false
        val nm = ctx.getSystemService(NotificationManager::class.java)
        return nm.areNotificationsEnabled() && nm.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }
    private fun resolve(ctx: Context, file: JSONObject): JSONObject? {
        val result = AgentClient.exec(ctx, listOf("capture", "index"), 2000)
        if (!result.ok) return null
        val index = runCatching { JSONArray(result.stdout) }.getOrNull() ?: return null
        fun identity(value: JSONObject) = CaptureNoticeIdentity(value.optString("name"), value.optString("package"), value.optString("origin"),
            if (value.has("size")) value.optLong("size", -1) else null, if (value.has("mtime")) value.optLong("mtime", -1) else null)
        val original = identity(file)
        val matches = (0 until index.length()).mapNotNull { index.optJSONObject(it) }.filter { item ->
            original.matches(identity(item)) &&
                item.optString("capture_id").matches(Regex("[a-f0-9]{32}"))
        }
        return matches.singleOrNull()
    }
    private fun deliver(ctx: Context, file: JSONObject, key: String, deadline: Long) {
        if (!enabled(ctx)) return
        val preferences = ctx.getSharedPreferences("capture_notifications", 0)
        if (preferences.contains(key)) return
        // One scheduler for both goals (index pickup + thumbnail): the initial
        // attempt waits up to the receipt deadline, later attempts back off.
        var indexed: JSONObject? = null
        do {
            indexed = resolve(ctx, file)
            if (indexed != null || SystemClock.elapsedRealtime() >= deadline) break
            Thread.sleep(2000)
        } while (true)
        val payload = JSONObject(file.toString()).put("capture_id", indexed?.optString("capture_id") ?: "")
        val image = indexed?.let { runCatching { ThumbnailCache.get(ctx, it.getString("capture_id")) }.getOrNull() }
        val withImage = post(ctx, payload, key, image?.absolutePath, false)
        // Remember only successfully permitted posts; a dismissed notice must not reappear on a repeated receipt.
        val edit = preferences.edit().putLong(key, System.currentTimeMillis())
        preferences.all.entries.sortedBy { (it.value as? Long) ?: 0L }.take((preferences.all.size - 511).coerceAtLeast(0)).forEach { edit.remove(it.key) }
        edit.apply()
        if (!withImage) retry(ctx, file, key, 0)
    }
    private fun retry(ctx: Context, file: JSONObject, key: String, attempt: Int) {
        if (attempt >= 20) return
        worker.schedule({
            runCatching {
                val nm = ctx.getSystemService(NotificationManager::class.java)
                if (!enabled(ctx) || nm.activeNotifications.none { it.tag == key && it.id == ID }) return@runCatching
                val indexed = resolve(ctx, file)
                val image = indexed?.let { runCatching { ThumbnailCache.get(ctx, it.getString("capture_id")) }.getOrNull() }
                val withImage = image != null && post(ctx, JSONObject(file.toString()).put("capture_id", indexed.getString("capture_id")), key, image.absolutePath, true)
                if (!withImage) retry(ctx, file, key, attempt + 1)
            }.onFailure { Log.w("ParasiteNotification", "Cannot update capture notice", it) }
        }, if (attempt < 3) 10 else 30, TimeUnit.SECONDS)
    }
    private fun post(ctx: Context, file: JSONObject, key: String, image: String?, update: Boolean): Boolean {
        if (!enabled(ctx)) return false
        val pkg = file.getString("package")
        val label = runCatching { ctx.packageManager.getApplicationLabel(ctx.packageManager.getApplicationInfo(pkg, 0)).toString() }.getOrDefault(pkg)
        val title = NativeStrings.t(ctx, Msg.captureNotificationTitle, label)
        val name = file.getString("name")
        val intent = Intent(ctx, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            data = Uri.parse("parasite://capture/${Uri.encode(key)}")
            putExtra(CaptureNotificationTap.EXTRA, file.toString())
        }
        val click = PendingIntent.getActivity(ctx, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val bitmap = image?.let { BitmapFactory.decodeFile(it) }
        if (image != null && bitmap == null) ThumbnailCache.invalidate(ctx, file.getString("capture_id"))
        val builder = Notification.Builder(ctx, CHANNEL).setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentTitle(title).setContentText(name).setContentIntent(click).setAutoCancel(true)
            .setOnlyAlertOnce(update).setCategory(Notification.CATEGORY_STATUS)
        if (bitmap != null) {
            builder.setLargeIcon(bitmap).setStyle(Notification.BigPictureStyle().bigPicture(bitmap).setBigContentTitle(title).setSummaryText(name))
        } else builder.setStyle(Notification.BigTextStyle().bigText(name))
        try {
            ctx.getSystemService(NotificationManager::class.java).notify(key, ID, builder.build())
            Log.i("ParasiteNotification", "capture_completed name=$name thumbnail=${bitmap != null} update=$update")
        }
        finally { bitmap?.recycle() }
        return bitmap != null
    }
}
