package com.rdcparasite.console

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.ByteArrayOutputStream
import java.io.InputStreamReader
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.io.File
import java.security.MessageDigest
import org.json.JSONObject

/**
 * The only bridge between the Flutter UI and the device.
 *
 * Privileged work goes through the module's root agent. App processes cannot see su on this ROM;
 * rdoc.sh owns deployment and capture operations, while Android APIs publish and share exports.
 */
class ModuleChannel(private val engine: FlutterEngine, private val activity: Activity) {

    companion object {
        const val METHOD_CHANNEL = "com.rdcparasite.console/module"
        const val LOG_CHANNEL = "com.rdcparasite.console/log"
        const val MODULE_DIR = "/data/adb/modules/parasite"
        const val DATA_DIR = "/data/adb/parasite"
        const val SCRIPT = "$MODULE_DIR/bin/rdoc.sh"
    }

    private var overlayListener: ((Boolean) -> Unit)? = null

    fun clearOverlayListener() {
        overlayListener?.let { OverlayBridge.runningListeners.remove(it) }
        overlayListener = null
    }

    private val pool = Executors.newCachedThreadPool()
    val notifications = NotificationPermission(activity)
    private var saveResult: MethodChannel.Result? = null
    private var saveArgs: Map<String, Any?>? = null



    fun register() {
        MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "environmentInfo" -> pool.execute {
                    try {
                        val info = EnvironmentInfo(activity).collect()
                        activity.runOnUiThread { result.success(info) }
                    } catch (e: Exception) {
                        activity.runOnUiThread { result.error("ENVIRONMENT", e.message, null) }
                    }
                }
                "openProject" -> try {
                    EnvironmentInfo(activity).openProject(call.argument<String>("url") ?: "")
                    result.success(null)
                } catch (e: Exception) { result.error("OPEN_PROJECT", e.message, null) }
                "exec" -> {
                    val cmd = call.argument<String>("cmd") ?: ""
                    val timeout = (call.argument<Int>("timeoutMs") ?: 15000).toLong()
                    pool.execute {
                        val args = call.argument<List<String>>("args")
                        val r = if (args != null) AgentClient.exec(activity, args, timeout)
                            else AgentClient.exec(activity, cmd, timeout)
                        activity.runOnUiThread {
                            result.success(mapOf("code" to r.code, "stdout" to r.stdout, "stderr" to r.stderr))
                        }
                    }
                }
                "shell" -> {
                    val cmd = call.argument<String>("cmd") ?: ""
                    val timeout = (call.argument<Int>("timeoutMs") ?: 15000).toLong()
                    pool.execute {
                        val r = AgentClient.shell(activity, cmd, timeout)
                        activity.runOnUiThread {
                            result.success(mapOf("code" to r.code, "stdout" to r.stdout, "stderr" to r.stderr))
                        }
                    }
                }
                "listActivities" -> pool.execute {
                    try {
                        val pkg = call.argument<String>("package") ?: ""
                        require(pkg.matches(Regex("[A-Za-z0-9_]+(\\.[A-Za-z0-9_]+)+"))) { "Invalid package" }
                        val pm = activity.packageManager
                        @Suppress("DEPRECATION")
                        val info = pm.getPackageInfo(pkg, PackageManager.GET_ACTIVITIES or PackageManager.MATCH_DISABLED_COMPONENTS)
                        val appState = pm.getApplicationEnabledSetting(pkg)
                        val appEnabled = when (appState) {
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> info.applicationInfo?.enabled == true
                            else -> false
                        }
                        val entries = (info.activities ?: emptyArray()).map { entry ->
                            val component = android.content.ComponentName(pkg, entry.name)
                            val enabled = when (pm.getComponentEnabledSetting(component)) {
                                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> entry.enabled
                                else -> false
                            }
                            mapOf("component" to component.flattenToString(), "name" to entry.name,
                                "enabled" to (appEnabled && enabled), "exported" to entry.exported,
                                "alias" to (entry.targetActivity != null))
                        }.distinctBy { it["component"] }
                        activity.runOnUiThread { result.success(entries) }
                    } catch (e: Exception) {
                        activity.runOnUiThread { result.error("ACTIVITY_LIST", e.message, null) }
                    }
                }
                "listApps" -> pool.execute {
                    try {
                        val apps = listApps()
                        activity.runOnUiThread { result.success(apps) }
                    } catch (e: Exception) {
                        Log.e("ParasiteApps", "Launcher query failed", e)
                        activity.runOnUiThread { result.error("APP_LIST", e.message, null) }
                    }
                }
                "agentState" -> pool.execute {
                    // the agent answering *is* the check: there is no su to probe on this ROM
                    val r = AgentClient.exec(activity, "agent status", 12000)
                    activity.runOnUiThread {
                        result.success(mapOf("granted" to r.ok, "detail" to r.text))
                    }
                }
                "hasOverlayPermission" -> result.success(canDrawOverlays())
                "notificationState" -> result.success(notifications.state())
                "requestNotificationPermission" -> notifications.request(result, call.argument<Boolean>("force") == true)
                "notificationSettings" -> { notifications.openSettings(); result.success(null) }
                "thumbnail" -> pool.execute {
                    val pkg = call.argument<String>("package") ?: ""
                    val origin = call.argument<String>("origin") ?: "media"
                    val name = call.argument<String>("name") ?: ""
                    val identity = "$pkg/$origin/$name/${call.argument<Number>("mtime")}/${call.argument<Number>("size")}"
                    val key = MessageDigest.getInstance("SHA-256").digest(identity.toByteArray())
                        .joinToString("") { "%02x".format(it) }
                    val folder = File(activity.filesDir, "captures/thumbs").apply { mkdirs() }
                    val image = File(folder, "$key.jpg")
                    if (!image.exists()) image.createNewFile()
                    val r = if (image.length() > 0) null else AgentClient.exec(activity,
                        listOf("capture", "thumbnail", pkg, origin, name, image.absolutePath), 30000)
                    activity.runOnUiThread { result.success(if (r == null || r.ok) image.absolutePath else null) }
                }
                "startExport" -> {
                    val args = (call.arguments as? Map<*, *>)?.entries?.associate { it.key.toString() to it.value } ?: emptyMap()
                    if (Build.VERSION.SDK_INT < 29) {
                        if (saveResult != null) { result.error("BUSY", "保存对话框已打开", null); return@setMethodCallHandler }
                        saveResult = result; saveArgs = args
                        activity.startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE).setType("application/octet-stream")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                            .putExtra(Intent.EXTRA_TITLE, args["name"] as? String), 7302)
                    } else startExport(args, null, result)
                }
                "exportState" -> result.success(ExportStore.list(activity).map { jsonMap(it) })
                "cancelExport" -> {
                    val id = call.argument<String>("id") ?: ""
                    CaptureExportService.cancel(activity, id)
                    result.success(null)
                }
                "deleteExport" -> {
                    val id = call.argument<String>("id") ?: ""
                    try {
                        ExportStore.delete(activity, id)
                        result.success(null)
                    } catch (e: Exception) { result.error("EXPORT", e.message, null) }
                }
                "shareCapture" -> {
                    val uri = Uri.parse(call.argument<String>("uri") ?: "")
                    val intent = Intent(Intent.ACTION_SEND).setType("application/octet-stream")
                        .putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    intent.clipData = android.content.ClipData.newRawUri("RDC", uri)
                    activity.startActivity(Intent.createChooser(intent, "分享 RDC")); result.success(null)
                }
                // startActivity must run on the platform thread; unlike the agent-backed calls
                // these do no blocking work, so no pool hop (shareCapture has the same shape)
                "sharePath" -> try {
                    shareCaptureFile(call.argument<String>("path") ?: "")
                    result.success(null)
                } catch (e: Exception) { result.error("SHARE", e.message, null) }
                "openFolder" -> try {
                    openCaptureFolder(call.argument<String>("path") ?: "")
                    result.success(null)
                } catch (e: Exception) { result.error("OPEN_FOLDER", e.message, null) }
                "requestOverlayPermission" -> {
                    requestOverlayPermission()
                    result.success(null)
                }
                "startOverlay" -> {
                    // deliberately not gated on Settings.canDrawOverlays: on this ROM that reports
                    // false even while appops has granted the capability (the window itself works),
                    // so the service tries to add its view and reports the real failure instead
                    OverlayBridge.lastError = ""
                    OverlayBridge.start(activity)
                    result.success(true)
                }
                "overlayError" -> result.success(OverlayBridge.lastError)
                "stopOverlay" -> {
                    OverlayBridge.stop(activity)
                    result.success(true)
                }
                "overlayRunning" -> result.success(OverlayService.running)
                "startLog" -> {
                    val lines = call.argument<Int>("lines") ?: 200
                    startLog(lines)
                    result.success(null)
                }
                "stopLog" -> {
                    stopLog()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(engine.dartExecutor.binaryMessenger, "com.rdcparasite.console/overlay")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                    clearOverlayListener()
                    overlayListener = { running -> sink.success(running) }
                    OverlayBridge.runningListeners.add(overlayListener!!)
                    sink.success(OverlayService.running)
                }
                override fun onCancel(args: Any?) { clearOverlayListener() }
            })

        EventChannel(engine.dartExecutor.binaryMessenger, LOG_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                    logSink = sink
                }

                override fun onCancel(args: Any?) {
                    logSink = null
                }
            }
        )
    }

    private fun startExport(args: Map<String, Any?>, uri: String?, result: MethodChannel.Result) {
        try {
            val id = CaptureExportService.start(activity, args, uri)
            result.success(mapOf("id" to id))
        } catch (e: Exception) { result.error("EXPORT", e.message, null) }
    }

    // ---------------------------------------------------------------- captures: share / reveal

    /** Only files the module itself reported (RenderDoc capture outputs) may leave the device.
     *  The module reports /sdcard paths; canonicalize so both the check and the FileProvider
     *  root lookup see the real /storage/emulated/N location. The package segment covers the
     *  target games' own folders and the collection folder the module moves finished captures
     *  into (Android/media/com.rdcparasite.console/files/RenderDoc), which matches as-is. */
    private fun captureFile(path: String): File {
        val f = File(path)
        require(f.isFile) { "产物不存在或已删除" }
        val real = f.canonicalFile
        require(real.absolutePath.matches(
            Regex("/storage/emulated/\\d+/Android/(media|data)/[A-Za-z0-9_.]+/files/RenderDoc/[^/]+"))) {
            "路径不在产物目录内"
        }
        return real
    }

    /** Shares a capture straight from storage: raw .rdc files have no MediaStore URI of ours
     *  to reuse like the export flow has, whether they still sit in the game's folder or in
     *  our own collection folder. */
    private fun shareCaptureFile(path: String) {
        val file = captureFile(path)
        val uri = androidx.core.content.FileProvider.getUriForFile(activity, "${activity.packageName}.files", file)
        val intent = Intent(Intent.ACTION_SEND).setType("application/octet-stream")
            .putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        intent.clipData = android.content.ClipData.newRawUri("RDC", uri)
        activity.startActivity(Intent.createChooser(intent, "分享 RDC"))
    }

    /** Reveals the folder holding a capture: DocumentsUI honours a directory document URI on
     *  modern Android; ROMs without that fall back to the tree picker seeded at the folder. */
    private fun openCaptureFolder(path: String) {
        val dir = captureFile(path).parentFile ?: throw IllegalStateException("无上级目录")
        val storage = dir.absolutePath.removePrefix("/storage/emulated/")
        val document = storage.substringAfter('/', "")
        require(document.isNotEmpty()) { "无法定位目录" }
        val uri = android.provider.DocumentsContract.buildDocumentUri(
            "com.android.externalstorage.documents", "primary:$document")
        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, android.provider.DocumentsContract.Document.MIME_TYPE_DIR)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        } catch (e: Exception) {
            activity.startActivity(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                .putExtra("android.provider.extra.INITIAL_URI", uri))
        }
    }

    fun saveResult(code: Int, data: Intent?): Boolean {
        val result = saveResult ?: return false
        if (code == Activity.RESULT_OK && data?.data != null) {
            runCatching { activity.contentResolver.takePersistableUriPermission(data.data!!,
                data.flags and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)) }
            startExport(saveArgs ?: emptyMap(), data.data.toString(), result)
        }
        else result.success(null)
        saveResult = null; saveArgs = null; return true
    }
    private fun jsonMap(json: JSONObject): Map<String, Any?> = json.keys().asSequence().associateWith {
        val value = json.opt(it); if (value == JSONObject.NULL) null else value
    }

    private var logSink: EventChannel.EventSink? = null


    // ---------------------------------------------------------------- apps

    /** Launcher apps only (declared via <queries>), with label, uid and a small PNG icon. */
    private fun listApps(): List<Map<String, Any>> {
        val pm = activity.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(intent, 0)
        }

        val seen = HashSet<String>()
        val out = ArrayList<Map<String, Any>>()
        for (ri in resolved) {
            val pkg = ri.activityInfo?.packageName ?: continue
            if (!seen.add(pkg)) continue
            val appInfo = ri.activityInfo.applicationInfo
            val entry = HashMap<String, Any>()
            entry["package"] = pkg
            entry["label"] = pm.getApplicationLabel(appInfo).toString()
            entry["uid"] = appInfo.uid
            entry["system"] = (appInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0
            iconPng(appInfo.loadIcon(pm))?.let { entry["icon"] = it }
            out.add(entry)
        }
        out.sortBy { (it["label"] as String).lowercase() }
        Log.i("ParasiteApps", "Launcher query: ${resolved.size} activities, ${out.size} packages")
        return out
    }

    private fun iconPng(drawable: Drawable?): ByteArray? {
        if (drawable == null) return null
        return try {
            val size = 96
            val bmp = if (drawable is BitmapDrawable && drawable.bitmap != null) {
                Bitmap.createScaledBitmap(drawable.bitmap, size, size, true)
            } else {
                val b = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                val c = Canvas(b)
                drawable.setBounds(0, 0, size, size)
                drawable.draw(c)
                b
            }
            val bos = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.PNG, 100, bos)
            bos.toByteArray()
        } catch (e: Exception) {
            null
        }
    }

    // ---------------------------------------------------------------- overlay permission

    private fun canDrawOverlays(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(activity)

    private fun requestOverlayPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(activity)) {
            val i = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${activity.packageName}"))
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(i)
        }
    }

    // ---------------------------------------------------------------- logcat stream

    // logcat needs root to see another process's entries, so it goes through the agent as a polled
    // tail (the file channel has no streaming)
    private var logThread: Thread? = null

    private fun startLog(lines: Int) {
        stopLog()
        logThread = Thread {
            val seen = LinkedHashSet<String>()
            while (!Thread.currentThread().isInterrupted) {
                val r = AgentClient.exec(activity, "log $lines", 15000)
                val body = r.stdout.trim()
                if (body.isNotEmpty()) {
                    body.split('\n').forEach { l ->
                        if (seen.add(l)) activity.runOnUiThread { logSink?.success(l) }
                    }
                    while (seen.size > 4000) seen.remove(seen.first())
                } else if (!r.ok) {
                    // synthetic status lines (agent timeouts and the like) carry no logcat
                    // timestamp of their own; give them the same bracketed shape so the
                    // log tab reads uniformly
                    activity.runOnUiThread { logSink?.success("${logStamp()} ${r.text}") }
                }
                try {
                    Thread.sleep(2000)
                } catch (e: InterruptedException) {
                    break
                }
            }
        }
        logThread?.start()
    }

    /** `[MM-DD HH:MM:SS.mmm]` in device local time, matching the module's log line stamps. */
    private fun logStamp(): String {
        val c = java.util.Calendar.getInstance()
        fun p(v: Int, w: Int = 2) = v.toString().padStart(w, '0')
        val month = p(c.get(java.util.Calendar.MONTH) + 1)
        val day = p(c.get(java.util.Calendar.DAY_OF_MONTH))
        val hour = p(c.get(java.util.Calendar.HOUR_OF_DAY))
        val minute = p(c.get(java.util.Calendar.MINUTE))
        val second = p(c.get(java.util.Calendar.SECOND))
        val millis = p(c.get(java.util.Calendar.MILLISECOND), 3)
        return "[$month-$day $hour:$minute:$second.$millis]"
    }

    private fun stopLog() {
        logThread?.interrupt()
        logThread = null
    }
}
