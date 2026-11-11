package com.rdcparasite.console

import android.app.Activity
import android.app.ActivityManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.os.SystemClock
import android.content.Intent
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.util.concurrent.TimeUnit

/** Local, unprivileged information. Never loads the capture layer or requests permissions. */
class EnvironmentInfo(private val activity: Activity) {
    fun collect(): Map<String, Any?> {
        val errors = linkedMapOf<String, String>()
        fun probe(name: String, action: () -> Any?): Any? = try { action() }
            catch (e: Exception) { errors[name] = e.message ?: e.javaClass.simpleName; null }
        val app = linkedMapOf<String, Any?>("package" to activity.packageName)
        probe("app", {
            @Suppress("DEPRECATION")
            val info = activity.packageManager.getPackageInfo(activity.packageName, 0)
            app["version"] = info.versionName
            @Suppress("DEPRECATION")
            app["build_number"] = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
            val icon = activity.packageManager.getApplicationIcon(activity.packageName)
            val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
            icon.setBounds(0, 0, 96, 96)
            icon.draw(Canvas(bitmap))
            val output = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
            app["icon_base64"] = android.util.Base64.encodeToString(output.toByteArray(), android.util.Base64.NO_WRAP)
            bitmap.recycle()
        })
        app["build_info"] = probe("app_build_info", {
            activity.assets.open("parasite_build_info.json").bufferedReader().use { it.readText() }
        })
        fun property(key: String): String? = probe(key, {
            val process = ProcessBuilder("/system/bin/getprop", key).start()
            try {
                if (!process.waitFor(2, TimeUnit.SECONDS)) throw IllegalStateException(NativeStrings.t(activity, Msg.environmentReadTimeout))
                process.inputStream.bufferedReader().use { it.readText().trim().ifEmpty { null } }
            } finally { process.destroy() }
        }) as String?
        val device = linkedMapOf<String, Any?>(
            "brand" to Build.BRAND, "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL, "android" to Build.VERSION.RELEASE,
            "sdk" to Build.VERSION.SDK_INT, "security_patch" to Build.VERSION.SECURITY_PATCH,
            "build_id" to Build.DISPLAY, "kernel" to System.getProperty("os.version"),
            "abis" to Build.SUPPORTED_ABIS.toList(), "cpu_cores" to Runtime.getRuntime().availableProcessors(),
            "soc" to if (Build.VERSION.SDK_INT >= 31) Build.SOC_MODEL else property("ro.soc.model"),
            "soc_manufacturer" to if (Build.VERSION.SDK_INT >= 31) Build.SOC_MANUFACTURER else property("ro.soc.manufacturer"),
            "uptime_ms" to SystemClock.elapsedRealtime()
        )
        device["memory_bytes"] = probe("memory", {
            val memory = ActivityManager.MemoryInfo()
            activity.getSystemService(ActivityManager::class.java).getMemoryInfo(memory)
            memory.totalMem
        })
        device["download_storage"] = probe("download_storage", {
            val downloads = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            // Query the backing volume even if Download has not been created yet.
            val stats = StatFs(if (downloads.exists()) downloads.absolutePath else Environment.getExternalStorageDirectory().absolutePath)
            mapOf("path" to downloads.absolutePath, "total_bytes" to stats.totalBytes, "available_bytes" to stats.availableBytes)
        })
        val graphics = linkedMapOf<String, Any?>("source" to NativeStrings.t(activity, Msg.environmentGraphicsSource))
        graphics["egl_implementation"] = property("ro.hardware.egl")
        graphics["vulkan_implementation"] = property("ro.hardware.vulkan")
        graphics["vulkan_version"] = probe("vulkan", {
            activity.packageManager.systemAvailableFeatures.firstOrNull { it.name == "android.hardware.vulkan.version" }
                ?.version?.let { "${it ushr 22}.${(it ushr 12) and 1023}.${it and 4095}" }
        })
        return mapOf("app" to app, "device" to device, "graphics" to graphics,
            "permissions" to NotificationPermission(activity).state() + mapOf(
                "overlay_granted" to android.provider.Settings.canDrawOverlays(activity),
                "overlay_running" to OverlayService.running,
                "overlay_error" to OverlayBridge.lastError), "errors" to errors)
    }

    fun openProject(url: String) {
        require(url in setOf("https://github.com/Axonsin/parasite", "https://github.com/Axonsin/renderdic", "https://renderdoc.org"))
        activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }
}
