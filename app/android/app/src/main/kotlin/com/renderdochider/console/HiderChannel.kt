package com.renderdochider.console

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
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.ByteArrayOutputStream
import java.io.InputStreamReader
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * The only bridge between the Flutter UI and the device.
 *
 * Everything privileged goes through the KernelSU su binary: this app has no KernelSU library (there
 * is no app-facing one on this build), and the module's rdoc.sh is already the single implementation
 * of "what does arming mean", so the app runs it instead of duplicating it.
 */
class HiderChannel(private val engine: FlutterEngine, private val activity: Activity) {

    companion object {
        const val METHOD_CHANNEL = "com.renderdochider.console/hider"
        const val LOG_CHANNEL = "com.renderdochider.console/log"
        const val MODULE_DIR = "/data/adb/modules/KSU_renderdochider"
        const val DATA_DIR = "/data/adb/rdoc_hider"
        const val SCRIPT = "$MODULE_DIR/bin/rdoc.sh"
    }

    private val pool = Executors.newCachedThreadPool()



    fun register() {
        MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "exec" -> {
                    val cmd = call.argument<String>("cmd") ?: ""
                    val timeout = (call.argument<Int>("timeoutMs") ?: 15000).toLong()
                    pool.execute {
                        val r = AgentClient.exec(activity, cmd, timeout)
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
                "listApps" -> pool.execute {
                    val apps = listApps()
                    activity.runOnUiThread { result.success(apps) }
                }
                "agentState" -> pool.execute {
                    // the agent answering *is* the check: there is no su to probe on this ROM
                    val r = AgentClient.exec(activity, "status", 12000)
                    activity.runOnUiThread {
                        result.success(mapOf("granted" to r.ok, "detail" to r.text))
                    }
                }
                "hasOverlayPermission" -> result.success(canDrawOverlays())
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
                    activity.runOnUiThread { logSink?.success(r.text) }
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

    private fun stopLog() {
        logThread?.interrupt()
        logThread = null
    }
}
