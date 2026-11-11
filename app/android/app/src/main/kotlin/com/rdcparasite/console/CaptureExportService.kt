package com.rdcparasite.console

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.MediaStore
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors

object ExportStore {
    internal fun folder(ctx: Context) = File(ctx.filesDir, "captures/exports").apply { mkdirs() }
    private fun file(ctx: Context, id: String): File {
        require(id.matches(Regex("[a-f0-9-]+"))) { "invalid export id" }
        return File(folder(ctx), "$id.json")
    }
    @Synchronized fun read(ctx: Context, id: String): JSONObject = JSONObject(file(ctx, id).readText())
    @Synchronized fun write(ctx: Context, id: String, json: JSONObject) {
        val output = file(ctx, id)
        val tmp = File(output.parentFile, "$id.tmp")
        tmp.writeText(json.toString()); check(tmp.renameTo(output))
    }
    @Synchronized fun update(ctx: Context, id: String, edit: (JSONObject) -> Unit) {
        val json = read(ctx, id); edit(json); write(ctx, id, json)
    }
    @Synchronized fun list(ctx: Context): List<JSONObject> = folder(ctx).listFiles().orEmpty()
        .filter { it.extension == "json" }.sortedByDescending { it.lastModified() }
        // "updated" is the record file's last write (epoch seconds, like capture mtimes):
        // when the job reached its current state
        .mapNotNull {
            runCatching { JSONObject(it.readText()).put("updated", it.lastModified() / 1000) }
                .getOrNull()
        }
    @Synchronized fun delete(ctx: Context, id: String): Boolean {
        // Only terminal records may go: an active job still owns its part file and worker,
        // and its record is the only handle the recovery path has to it.
        val json = runCatching { read(ctx, id) }.getOrNull()
            ?: return false
        check(json.optString("state") in listOf("done", "error", "cancelled")) { NativeStrings.t(ctx, Msg.exportCannotDeleteActive) }
        return file(ctx, id).delete()
    }
}

/** User-started foreground transfer; root jobs return promptly and never monopolise the agent. */
class CaptureExportService : Service() {
    companion object {
        private const val NOTIFICATION = 4712
        @Volatile var running = false
        @Volatile private var workerThread: Thread? = null
        @Volatile private var workerId: String? = null
        fun cancel(ctx: Context, id: String) {
            ExportStore.update(ctx, id) { it.put("cancel", true) }
            if (workerId == id) workerThread?.interrupt()
        }
        @Synchronized fun start(ctx: Context, args: Map<String, Any?>, uri: String?): String {
            require((args["capture_id"] as? String)?.matches(Regex("[a-f0-9]{32}")) == true) { NativeStrings.t(ctx, Msg.exportMissingCaptureId) }
            val size = (args["size"] as? Number)?.toLong() ?: 0
            val reserved = ExportStore.list(ctx).filter { it.optString("state") in listOf("queued", "copying", "publishing") }
                .sumOf { it.optLong("total").coerceAtLeast(0) * 2 }
            val available = StatFs(ctx.filesDir.absolutePath).availableBytes - reserved
            require(size > 0 && size < (available - 16 * 1024 * 1024) / 2) { NativeStrings.t(ctx, Msg.exportNoSpace) }
            val id = UUID.randomUUID().toString()
            val part = File(ExportStore.folder(ctx), "$id.part")
            check(part.createNewFile())
            val json = JSONObject(args).put("id", id).put("state", "queued").put("bytes", 0)
                .put("total", size).put("part", part.absolutePath).put("cancel", false)
            if (uri != null) json.put("uri", uri)
            try {
                ExportStore.write(ctx, id, json)
                ctx.startForegroundService(Intent(ctx, CaptureExportService::class.java).putExtra("id", id))
            } catch (e: Exception) {
                part.delete(); runCatching { ExportStore.update(ctx, id) { it.put("state", "error").put("error", e.message) } }; throw e
            }
            return id
        }
    }
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val requests = ExportRequestQueue()
    @Volatile private var destroyed = false
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("exports", NativeStrings.t(this, Msg.exportChannelName), NotificationManager.IMPORTANCE_LOW))
        startForeground(NOTIFICATION, notification(NativeStrings.t(this, Msg.exportPreparing), 0))
        running = true
    }
    private fun notification(text: String, progress: Int): Notification = Notification.Builder(this, "exports")
        .setSmallIcon(android.R.drawable.ic_menu_save).setContentTitle(NativeStrings.t(this, Msg.exportNotificationTitle))
        .setContentText(text).setOngoing(true).setProgress(100, progress, progress == 0).build()
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        requests.observe(startId)
        try {
            val ids = intent?.getStringExtra("id")?.let { listOf(it) } ?: ExportStore.list(this).filter {
                it.optString("state") in listOf("queued", "copying", "publishing")
            }.map { it.getString("id") }
            for (id in ids) {
                if (ExportStore.read(this, id).optString("state") in listOf("queued", "copying", "publishing")) requests.offer(id, startId)
            }
            runNext()
        } catch (e: Exception) {
            android.util.Log.e("ParasiteExport", "Cannot load export request", e)
            requests.idleStartId()?.let { stopSelfResult(it) }
        }
        return START_STICKY
    }
    private fun runNext() {
        if (destroyed || requests.active != null) return
        val request = requests.next()
        if (request == null) {
            requests.idleStartId()?.let { if (stopSelfResult(it)) stopForeground(STOP_FOREGROUND_REMOVE) }
            return
        }
        val id = request.id
        try {
            executor.execute {
                try { transfer(id) }
                finally { main.post { if (!destroyed && requests.finish(id)) runNext() } }
            }
        } catch (e: Exception) {
            requests.finish(id)
            runCatching { ExportStore.update(this, id) { it.put("state", "error").put("error", e.message) } }
            runNext()
        }
    }
    override fun onDestroy() {
        destroyed = true; running = false
        main.removeCallbacksAndMessages(null)
        executor.shutdownNow()
        super.onDestroy()
    }
    private fun cancelled(id: String) = ExportStore.read(this, id).optBoolean("cancel")
    private fun progress(id: String, stage: String, bytes: Long, total: Long) {
        ExportStore.update(this, id) { it.put("state", stage).put("bytes", bytes).put("total", total) }
        val percent = if (total > 0) (bytes * 100 / total).toInt() else 0
        val text = if (stage == "copying") NativeStrings.t(this, Msg.exportProgressCopying, percent)
            else NativeStrings.t(this, Msg.exportProgressPublishing, percent)
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION, notification(text, percent))
    }
    private fun transfer(id: String) {
        workerThread = Thread.currentThread(); workerId = id
        var uri: Uri? = null
        var rootJob = ""
        var complete = false
        var part: File? = null
        try {
            val initial = ExportStore.read(this, id)
            part = File(initial.getString("part"))
            initial.optString("uri").takeIf { it.isNotEmpty() }?.let { uri = Uri.parse(it) }
            if (cancelled(id)) throw InterruptedException(NativeStrings.t(this, Msg.exportCancelled))
            rootJob = initial.optString("rootJob", id)
            ExportStore.update(this, id) { it.put("rootJob", rootJob) }
            if (initial.optString("state") == "queued") {
                val r = AgentClient.exec(this, listOf("capture", "export-start", initial.getString("capture_id"), part.absolutePath, rootJob), 30000)
                check(r.ok) { r.text }
                rootJob = JSONObject(r.stdout).getString("job")
                ExportStore.update(this, id) { it.put("rootJob", rootJob).put("state", "copying") }
            }
            var copied: JSONObject
            while (true) {
                if (cancelled(id)) {
                    AgentClient.exec(this, listOf("capture", "export-cancel", rootJob))
                    throw InterruptedException(NativeStrings.t(this, Msg.exportCancelled))
                }
                val r = AgentClient.exec(this, listOf("capture", "export-status", rootJob), 15000)
                check(r.ok) { r.text }
                copied = JSONObject(r.stdout)
                when (copied.optString("state")) {
                    "done" -> break
                    "error", "cancelled" -> error(NativeStrings.t(this, Msg.exportReadFailed, copied))
                }
                progress(id, "copying", copied.optLong("bytes"), copied.optLong("total"))
                Thread.sleep(1000)
            }
            val expected = copied.getString("sha256")
            val total = copied.getLong("total")
            check(part.length() == total) { NativeStrings.t(this, Msg.exportPartSizeMismatch) }
            ExportStore.update(this, id) { it.put("sha256", expected) }
            val existing = ExportStore.read(this, id).optString("uri")
            if (existing.isNotEmpty()) uri = Uri.parse(existing)
            else if (Build.VERSION.SDK_INT >= 29) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, initial.getString("name"))
                    put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/RDCParasite")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: error(NativeStrings.t(this, Msg.exportCreateDownloadFailed))
                ExportStore.update(this, id) { it.put("uri", uri.toString()) }
            } else error(NativeStrings.t(this, Msg.exportNeedSystemSaver))
            val digest = MessageDigest.getInstance("SHA-256")
            contentResolver.openOutputStream(uri!!, "wt")!!.use { out ->
                part.inputStream().use { input ->
                    val buffer = ByteArray(1024 * 1024)
                    var written = 0L
                    var notified = 0L
                    while (true) {
                        if (cancelled(id)) throw InterruptedException(NativeStrings.t(this, Msg.exportCancelled))
                        val n = input.read(buffer); if (n < 0) break
                        out.write(buffer, 0, n); digest.update(buffer, 0, n); written += n
                        if (written - notified >= 8 * 1024 * 1024) {
                            progress(id, "publishing", written, total); notified = written
                        }
                    }
                    out.flush(); check(written == total) { NativeStrings.t(this, Msg.exportSizeMismatch) }
                }
            }
            check(digest.digest().joinToString("") { "%02x".format(it) } == expected) { NativeStrings.t(this, Msg.exportShaMismatch) }
            val stored = MessageDigest.getInstance("SHA-256")
            contentResolver.openInputStream(uri!!)!!.use { input ->
                val buffer = ByteArray(1024 * 1024)
                while (true) {
                    if (cancelled(id)) throw InterruptedException(NativeStrings.t(this, Msg.exportCancelled))
                    val n = input.read(buffer); if (n < 0) break; stored.update(buffer, 0, n)
                }
            }
            check(stored.digest().joinToString("") { "%02x".format(it) } == expected) { NativeStrings.t(this, Msg.exportVerifyFailed) }
            if (Build.VERSION.SDK_INT >= 29) contentResolver.update(uri!!,
                ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            var displayName = initial.getString("name")
            contentResolver.query(uri!!, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) displayName = it.getString(0)
            }
            ExportStore.update(this, id) { it.put("state", "done").put("bytes", total).put("total", total)
                .put("path", if (Build.VERSION.SDK_INT >= 29) "Download/RDCParasite/$displayName" else uri.toString()) }
            complete = true
        } catch (e: Exception) {
            val cancel = runCatching { cancelled(id) }.getOrDefault(false)
            runCatching { ExportStore.update(this, id) { it.put("state", if (cancel) "cancelled" else "error")
                .put("error", e.message ?: e.toString()) } }
                .onFailure { android.util.Log.e("ParasiteExport", "Cannot publish failure state", it) }
        } finally {
            Thread.interrupted() // cancellation still needs to submit the root job cancellation
            if (!complete && rootJob.isNotEmpty()) runCatching {
                AgentClient.exec(this, listOf("capture", "export-cancel", rootJob))
            }
            if (!complete && uri != null) runCatching { contentResolver.delete(uri!!, null, null) }
            part?.delete()
            workerThread = null; workerId = null
        }
    }
}
