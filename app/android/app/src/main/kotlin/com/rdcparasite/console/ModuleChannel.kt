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
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.io.File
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

    @Volatile private var disposed = false
    private val pending = ConcurrentHashMap.newKeySet<OnceResult>()
    private val methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
    private val overlayChannel = EventChannel(engine.dartExecutor.binaryMessenger, "com.rdcparasite.console/overlay")
    private val logChannel = EventChannel(engine.dartExecutor.binaryMessenger, LOG_CHANNEL)
    private val progressChannel = EventChannel(engine.dartExecutor.binaryMessenger, "com.rdcparasite.console/progress")
    private val captureChannel = EventChannel(engine.dartExecutor.binaryMessenger, "com.rdcparasite.console/capture_notifications")
    private val controlChannel = EventChannel(engine.dartExecutor.binaryMessenger, "com.rdcparasite.console/control_results")
    private var controlListener: ((Map<String, Any>) -> Unit)? = null
    private var captureListener: (() -> Unit)? = null
    private var progressListener: ((String, String) -> Unit)? = null
    private class OnceResult(val owner: ModuleChannel, val raw: MethodChannel.Result) : MethodChannel.Result {
        private val complete = AtomicBoolean(false)
        private fun finish(action: () -> Unit) {
            owner.activity.runOnUiThread {
                if (!complete.compareAndSet(false, true)) return@runOnUiThread
                owner.pending.remove(this)
                if (!owner.disposed) action()
            }
        }
        override fun success(value: Any?) = finish { raw.success(value) }
        override fun error(code: String, message: String?, details: Any?) = finish { raw.error(code, message, details) }
        override fun notImplemented() = finish { raw.notImplemented() }
        fun abort() { if (complete.compareAndSet(false, true)) raw.error("CLOSED", NativeStrings.t(owner.activity, Msg.moduleActivityClosedRetry), null) }
    }
    private fun submit(result: MethodChannel.Result, action: () -> Unit) {
        if (disposed) { result.error("CLOSED", NativeStrings.t(activity, Msg.commonActivityClosed), null); return }
        try { pool.execute { try { if (!disposed) action() } catch (e: Exception) { result.error("IO", e.message, null) } } }
        catch (e: java.util.concurrent.RejectedExecutionException) { result.error("CLOSED", e.message, null) }
    }
    fun dispose() {
        if (disposed) return
        pending.toList().forEach { it.abort() }; pending.clear()
        disposed = true
        pendingSave.take()
        pendingWallpaper.take()
        stopLog(); logSink = null; clearOverlayListener()
        notifications.dispose()
        pool.shutdownNow()
        methodChannel.setMethodCallHandler(null)
        overlayChannel.setStreamHandler(null); logChannel.setStreamHandler(null)
        progressListener?.let { RealtimeClient.progressListeners.remove(it) }; progressListener = null
        progressChannel.setStreamHandler(null)
        captureListener?.let { CaptureNotificationTap.listeners.remove(it) }; captureListener = null
        captureChannel.setStreamHandler(null)
        clearControlListener()
        controlChannel.setStreamHandler(null)
    }
    private var overlayListener: ((Boolean) -> Unit)? = null

    fun clearOverlayListener() {
        overlayListener?.let { OverlayBridge.runningListeners.remove(it) }
        overlayListener = null
    }

    private fun clearControlListener() {
        controlListener?.let { OverlayBridge.controlListeners.remove(it) }
        controlListener = null
    }

    private val pool = Executors.newCachedThreadPool()
    val notifications = NotificationPermission(activity)
    private val pendingSave = PendingLaunch<Pair<MethodChannel.Result, Map<String, Any?>>>()
    private val pendingWallpaper = PendingLaunch<MethodChannel.Result>()
    private val wallpapers = WallpaperStore(activity)



    fun register() {
        CaptureNotifications.initialize(activity)
        RealtimeClient.prepare(activity)
        controlChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                clearControlListener()
                controlListener = { event: Map<String, Any> -> if (!disposed) sink.success(event) }
                    .also { OverlayBridge.controlListeners.add(it) }
            }
            override fun onCancel(arguments: Any?) { clearControlListener() }
        })
        captureChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                captureListener?.let { CaptureNotificationTap.listeners.remove(it) }
                captureListener = { if (!disposed) sink.success(true) }.also { CaptureNotificationTap.listeners.add(it) }
            }
            override fun onCancel(arguments: Any?) {
                captureListener?.let { CaptureNotificationTap.listeners.remove(it) }; captureListener = null
            }
        })
        progressChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                progressListener?.let { RealtimeClient.progressListeners.remove(it) }
                progressListener = { id: String, message: String -> activity.runOnUiThread {
                    if (!disposed) sink.success(mapOf(
                        "request_id" to id,
                        "message" to message,
                        // Locale-independent form of the old "结果已确认" prefix test: the message
                        // text is now localized, so consumers must not match on it.
                        "confirmed" to message.startsWith(NativeStrings.t(activity, Msg.realtimeResultConfirmedPrefix))))
                } }.also { RealtimeClient.progressListeners.add(it) }
            }
            override fun onCancel(arguments: Any?) {
                progressListener?.let { RealtimeClient.progressListeners.remove(it) }; progressListener = null
            }
        })
        methodChannel.setMethodCallHandler { call, rawResult ->
            val requestStarted = android.os.SystemClock.elapsedRealtime()
            val result = OnceResult(this, rawResult)
            pending.add(result)
            if (disposed) { result.error("CLOSED", NativeStrings.t(activity, Msg.commonActivityClosed), null); return@setMethodCallHandler }
            when (call.method) {
                "getLanguage" -> result.success(AppLocale.choice(activity))
                "setLanguage" -> submit(result) {
                    val language = call.argument<String>("language")
                    if (AppLocale.save(activity, language)) result.success(null)
                    else result.error("LANGUAGE_WRITE", NativeStrings.t(activity, Msg.moduleLanguageSaveFailed), null)
                }
                "consumeCaptureNotification" -> result.success(CaptureNotificationTap.consume())
                "getWallpaperSettings" -> submit(result) { result.success(wallpapers.get()) }
                "setWallpaperSettings" -> submit(result) {
                    result.success(wallpapers.set(
                        requireNotNull(call.argument<Boolean>("enabled")),
                        requireNotNull(call.argument<Number>("opacity")).toDouble(),
                        requireNotNull(call.argument<Number>("blur")).toDouble(),
                        requireNotNull(call.argument<Number>("cardTransparency")).toDouble(),
                    ))
                }
                "resetWallpaper" -> submit(result) { result.success(wallpapers.reset()) }
                "pickWallpaper" -> try {
                    val launched = pendingWallpaper.launch(result) {
                        activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("image/*")
                            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/jpeg", "image/png", "image/webp")), 7303)
                    }
                    if (!launched) result.error("BUSY", NativeStrings.t(activity, Msg.modulePickerBusy), null)
                } catch (e: Exception) { result.error("WALLPAPER_PICK", e.message, null) }
                "getThemeMode" -> result.success(activity.getSharedPreferences("appearance", 0).getString("themeMode", "system"))
                "setThemeMode" -> submit(result) {
                    try {
                        val mode = call.argument<String>("mode")
                        require(mode in listOf("light", "dark", "system")) { "Invalid theme mode" }
                        val saved = activity.getSharedPreferences("appearance", 0)
                            .edit().putString("themeMode", mode).commit()
                        activity.runOnUiThread {
                            if (saved) result.success(null)
                            else result.error("THEME_WRITE", NativeStrings.t(activity, Msg.moduleThemeSaveFailed), null)
                        }
                    } catch (e: Exception) {
                        activity.runOnUiThread { result.error("THEME_WRITE", e.message, null) }
                    }
                }
                "environmentInfo" -> submit(result) {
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
                    val args = requireNotNull(call.argument<List<String>>("args"))
                    val timeout = (call.argument<Int>("timeoutMs") ?: 15000).toLong()
                    submit(result) {
                        val r = if (call.argument<Boolean>("fresh") == true && args == listOf("status"))
                            AgentClient.exec(activity, listOf("status", "fresh"), timeout, requestStarted)
                        else AgentClient.exec(activity, args, timeout, requestStarted)
                        activity.runOnUiThread {
                            result.success(mapOf("code" to r.code, "stdout" to r.stdout, "stderr" to r.stderr))
                        }
                    }
                }
                "listActivities" -> submit(result) {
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
                "listApps" -> submit(result) {
                    try {
                        val apps = listApps()
                        activity.runOnUiThread { result.success(apps) }
                    } catch (e: Exception) {
                        Log.e("ParasiteApps", "Launcher query failed", e)
                        activity.runOnUiThread { result.error("APP_LIST", e.message, null) }
                    }
                }
                "agentState" -> submit(result) {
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
                "thumbnail" -> submit(result) {
                    val id = call.argument<String>("capture_id") ?: ""
                    result.success(ThumbnailCache.get(activity.applicationContext, id).absolutePath)
                }

                "startExport" -> {
                    val args = (call.arguments as? Map<*, *>)?.entries?.associate { it.key.toString() to it.value } ?: emptyMap()
                    if (Build.VERSION.SDK_INT < 29) {
                        try {
                            val started = pendingSave.launch(result to args) {
                                activity.startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT)
                                    .addCategory(Intent.CATEGORY_OPENABLE).setType("application/octet-stream")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                                    .putExtra(Intent.EXTRA_TITLE, args["name"] as? String), 7302)
                            }
                            if (!started) result.error("BUSY", NativeStrings.t(activity, Msg.moduleSaveDialogBusy), null)
                        } catch (e: Exception) { result.error("SAVE", e.message, null) }
                    } else submit(result) { startExport(args, null, result) }
                }
                "exportState" -> submit(result) { result.success(ExportStore.list(activity).map { jsonMap(it) }) }
                "cancelExport" -> submit(result) {
                    val id = call.argument<String>("id") ?: ""
                    CaptureExportService.cancel(activity, id)
                    result.success(null)
                }
                "deleteExport" -> submit(result) {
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
                    activity.startActivity(Intent.createChooser(intent, NativeStrings.t(activity, Msg.moduleShareChooserTitle))); result.success(null)
                }
                // startActivity must run on the platform thread; unlike the agent-backed calls
                // these do no blocking work, so no pool hop (shareCapture has the same shape)
                "sharePath" -> try {
                    shareCaptureFile(call.argument<String>("path") ?: "")
                    result.success(null)
                } catch (e: Exception) { result.error("SHARE", e.message, null) }
                "sharePaths" -> try {
                    @Suppress("UNCHECKED_CAST")
                    shareCaptureFiles(call.argument<List<String>>("paths") ?: emptyList())
                    result.success(null)
                } catch (e: Exception) { result.error("SHARE", e.message, null) }
                "openFolder" -> try {
                    openCaptureFolder(call.argument<String>("path") ?: "")
                    result.success(null)
                } catch (e: Exception) { result.error("OPEN_FOLDER", e.message, runCatching { mapOf("directory" to captureFile(call.argument<String>("path") ?: "", false).parentFile!!.canonicalPath) }.getOrNull()) }
                "openLogFolder" -> try {
                    openLogFolder()
                    result.success(null)
                } catch (e: Exception) { result.error("OPEN_FOLDER", e.message, mapOf("directory" to logsFolder().absolutePath)) }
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
                    startLog()
                    result.success(null)
                }
                "stopLog" -> {
                    stopLog()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        overlayChannel.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                    clearOverlayListener()
                    overlayListener = { running -> if (!disposed) sink.success(running) }
                    OverlayBridge.runningListeners.add(overlayListener!!)
                    sink.success(OverlayService.running)
                }
                override fun onCancel(args: Any?) { clearOverlayListener() }
            })

        logChannel.setStreamHandler(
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
    private fun captureFile(path: String, requireReadable: Boolean = true): File {
        val f = File(path)
        require(!requireReadable || f.isFile) { NativeStrings.t(activity, Msg.moduleCaptureMissing) }
        val real = f.canonicalFile
        require(real.absolutePath.matches(
            Regex("/storage/emulated/\\d+/Android/(media|data)/[A-Za-z0-9_.]+/files/RenderDoc/[^/]+"))) {
            NativeStrings.t(activity, Msg.modulePathOutsideCapture)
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
        activity.startActivity(Intent.createChooser(intent, NativeStrings.t(activity, Msg.moduleShareChooserTitle)))
    }

    /** Multi-file variant: one system chooser over ACTION_SEND_MULTIPLE. ClipData carries
     *  every URI so the grant propagates to receivers beyond the first. */
    private fun shareCaptureFiles(paths: List<String>) {
        val uris = paths.asSequence()
            .filter { it.isNotEmpty() }
            .map { captureFile(it) }
            .map { androidx.core.content.FileProvider.getUriForFile(activity, "${activity.packageName}.files", it) }
            .toList()
        if (uris.isEmpty()) return
        val clip = android.content.ClipData.newRawUri("RDC", uris.first())
        uris.drop(1).forEach { clip.addItem(android.content.ClipData.Item(it)) }
        val intent = Intent(Intent.ACTION_SEND_MULTIPLE).setType("application/octet-stream")
            .putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        intent.clipData = clip
        activity.startActivity(Intent.createChooser(intent, NativeStrings.t(activity, Msg.moduleShareChooserTitle)))
    }

    /** Reveals a directory: DocumentsUI honours a directory document URI on
     *  modern Android; ROMs without that fall back to the tree picker seeded at the folder. */
    private fun openCaptureFolder(path: String) {
        browseDirectory(captureFile(path).parentFile ?: throw IllegalStateException(NativeStrings.t(activity, Msg.moduleNoParentFolder)))
    }

    /** The module's daily logs land in this app's media tree (LOG_DIR in the module's
     *  rdoc-logs.sh); this is the FUSE view of that dir, browsable without root.
     *  getExternalMediaDirs is the authoritative base on this device, but its /files
     *  suffix has drifted across Android versions, so normalize before appending. */
    private fun logsFolder(): File {
        val media = activity.getExternalMediaDirs()?.firstOrNull()
        val base = when {
            media == null -> File(android.os.Environment.getExternalStorageDirectory(),
                "Android/media/${activity.packageName}/files")
            media.name == "files" -> media
            else -> File(media, "files")
        }
        return File(base, "logs")
    }

    private fun openLogFolder() {
        val dir = logsFolder()
        if (!dir.isDirectory) throw IllegalStateException(NativeStrings.t(activity, Msg.moduleLogFolderMissing))
        browseDirectory(dir)
    }

    private fun browseDirectory(dir: File) {
        val storage = dir.absolutePath.removePrefix("/storage/emulated/")
        val document = storage.substringAfter('/', "")
        require(document.isNotEmpty()) { NativeStrings.t(activity, Msg.moduleFolderUnresolved) }
        val uri = android.provider.DocumentsContract.buildDocumentUri(
            "com.android.externalstorage.documents", "primary:$document")
        val browse = Intent(Intent.ACTION_VIEW).setDataAndType(uri, android.provider.DocumentsContract.Document.MIME_TYPE_DIR)
        @Suppress("DEPRECATION")
        val choices = activity.packageManager.queryIntentActivities(browse, PackageManager.MATCH_DEFAULT_ONLY)
            .filter { it.activityInfo.exported && !it.activityInfo.name.contains("picker", ignoreCase = true) }
            .sortedByDescending { it.activityInfo.name.endsWith(".files.FilesActivity") &&
                (it.activityInfo.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0 }
        val errors = mutableListOf<String>()
        for (choice in choices) {
            try {
                activity.startActivity(Intent(browse).setClassName(choice.activityInfo.packageName, choice.activityInfo.name))
                return
            } catch (e: Exception) { errors.add(e.javaClass.simpleName) }
        }
        throw IllegalStateException(
            if (errors.isEmpty()) NativeStrings.t(activity, Msg.moduleBrowseFailed)
            else NativeStrings.t(activity, Msg.moduleBrowseFailedDetail, errors.joinToString()))
    }

    fun saveResult(code: Int, data: Intent?): Boolean {
        val request = pendingSave.take() ?: return false
        val result = request.first
        val args = request.second
        if (code == Activity.RESULT_OK && data?.data != null) {
            runCatching { activity.contentResolver.takePersistableUriPermission(data.data!!,
                data.flags and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)) }
            submit(result) { startExport(args, data.data.toString(), result) }
        } else result.success(null)
        return true
    }
    fun wallpaperResult(code: Int, data: Intent?) {
        val result = pendingWallpaper.take() ?: return
        val uri = data?.data
        if (code != Activity.RESULT_OK || uri == null) { result.success(null); return }
        submit(result) { result.success(wallpapers.import(uri) { !disposed }) }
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
            Log.w("ModuleChannel", "app icon render failed", e)
            null
        }
    }

    // ---------------------------------------------------------------- overlay permission

    private fun canDrawOverlays(): Boolean = Settings.canDrawOverlays(activity)

    private fun requestOverlayPermission() {
        if (!Settings.canDrawOverlays(activity)) {
            val i = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${activity.packageName}"))
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(i)
        }
    }

    // ---------------------------------------------------------------- logcat stream

    // logcat needs root to see another process's entries, so it goes through the agent as a polled
    // tail (the file channel has no streaming)
    private fun startLog() {
        stopLog()
        RuntimeLogs.subscribe(activity, this) { line ->
            activity.runOnUiThread { if (!disposed) logSink?.success(line) }
        }
    }

    private fun stopLog() {
        RuntimeLogs.unsubscribe(this)
    }
}
