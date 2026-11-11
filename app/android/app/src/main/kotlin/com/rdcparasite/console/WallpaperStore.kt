package com.rdcparasite.console

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import java.io.File
import java.io.FileOutputStream

/** App-private, bounded static wallpapers; no root or persistent URI permission. */
class WallpaperStore(private val context: Context) {
    private val preferences = context.getSharedPreferences("appearance", 0)
    private val folder = File(context.filesDir, "wallpaper")
    private fun ownedFile(path: String?): File? = path?.let { value ->
        File(value).takeIf { it.parentFile?.canonicalFile == folder.canonicalFile }
    }

    @Synchronized fun get(): Map<String, Any?> {
        val image = ownedFile(preferences.getString("wallpaper_path", null))?.takeIf { it.isFile }
        // Every write goes through commit()'s range require, so plain coercion is enough here.
        return mapOf(
            "path" to image?.absolutePath,
            "enabled" to (image != null && preferences.getBoolean("wallpaper_enabled", false)),
            "opacity" to preferences.getFloat("wallpaper_opacity", 0.6f).toDouble().coerceIn(0.0, 1.0),
            "blur" to preferences.getFloat("wallpaper_blur", 0f).toDouble().coerceIn(0.0, 20.0),
            "cardTransparency" to preferences.getFloat("wallpaper_card_transparency", 0.12f).toDouble().coerceIn(0.0, 1.0),
        )
    }

    private fun commit(enabled: Boolean, path: String?, opacity: Double, blur: Double, cardTransparency: Double) {
        val previous = get()
        fun write(values: Map<String, Any?>) = preferences.edit()
            .putBoolean("wallpaper_enabled", values["enabled"] as Boolean)
            .putString("wallpaper_path", values["path"] as String?)
            .putFloat("wallpaper_opacity", (values["opacity"] as Number).toFloat())
            .putFloat("wallpaper_blur", (values["blur"] as Number).toFloat())
            .putFloat("wallpaper_card_transparency", (values["cardTransparency"] as Number).toFloat()).commit()
        if (!write(mapOf("enabled" to enabled, "path" to path, "opacity" to opacity, "blur" to blur, "cardTransparency" to cardTransparency))) {
            // A failed disk commit also changes the SharedPreferences memory cache.
            write(previous)
            error(NativeStrings.t(context, Msg.wallpaperSaveSettingsFailed))
        }
    }

    @Synchronized fun set(enabled: Boolean, opacity: Double, blur: Double, cardTransparency: Double): Map<String, Any?> {
        require(opacity.isFinite() && opacity in 0.0..1.0 && blur.isFinite() && blur in 0.0..20.0 && cardTransparency.isFinite() && cardTransparency in 0.0..1.0) { "Invalid wallpaper parameters" }
        val path = get()["path"] as String?
        require(!enabled || path != null) { NativeStrings.t(context, Msg.wallpaperChooseFirst) }
        commit(enabled, path, opacity, blur, cardTransparency)
        return get()
    }

    @Synchronized fun reset(): Map<String, Any?> {
        val previous = ownedFile(preferences.getString("wallpaper_path", null))
        commit(false, null, 0.6, 0.0, 0.12)
        previous?.delete()
        return get()
    }

    @Synchronized fun import(uri: Uri, active: () -> Boolean): Map<String, Any?> {
        check(folder.isDirectory || folder.mkdirs()) { NativeStrings.t(context, Msg.wallpaperCreateFolderFailed) }
        val source = File.createTempFile("source-", ".tmp", folder)
        var decoded: Bitmap? = null
        var oriented: Bitmap? = null
        var image: File? = null
        var saved = false
        try {
            context.contentResolver.openInputStream(uri).use { input ->
                requireNotNull(input) { NativeStrings.t(context, Msg.wallpaperReadFailed) }
                FileOutputStream(source).use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        check(active()) { NativeStrings.t(context, Msg.commonActivityClosed) }
                        val count = input.read(buffer)
                        if (count < 0) break
                        total += count
                        require(total <= 32L * 1024 * 1024) { NativeStrings.t(context, Msg.wallpaperTooLarge) }
                        output.write(buffer, 0, count)
                    }
                }
            }
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(source.absolutePath, bounds)
            require(bounds.outWidth > 0 && bounds.outHeight > 0 && bounds.outMimeType in
                listOf("image/jpeg", "image/png", "image/webp")) { NativeStrings.t(context, Msg.wallpaperInvalidFormat) }
            var sample = 1
            val longest = maxOf(bounds.outWidth, bounds.outHeight)
            while (longest.toLong() > 2560L * sample) sample *= 2
            decoded = requireNotNull(BitmapFactory.decodeFile(source.absolutePath, BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            })) { NativeStrings.t(context, Msg.wallpaperDecodeFailed) }
            val orientation = try {
                ExifInterface(source.absolutePath).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            } catch (_: Exception) { ExifInterface.ORIENTATION_NORMAL }
            val matrix = Matrix().apply {
                when (orientation) {
                    ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> setScale(-1f, 1f)
                    ExifInterface.ORIENTATION_ROTATE_180 -> setRotate(180f)
                    ExifInterface.ORIENTATION_FLIP_VERTICAL -> setScale(1f, -1f)
                    ExifInterface.ORIENTATION_TRANSPOSE -> { setRotate(90f); postScale(-1f, 1f) }
                    ExifInterface.ORIENTATION_ROTATE_90 -> setRotate(90f)
                    ExifInterface.ORIENTATION_TRANSVERSE -> { setRotate(270f); postScale(-1f, 1f) }
                    ExifInterface.ORIENTATION_ROTATE_270 -> setRotate(270f)
                }
            }
            oriented = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
            val jpeg = bounds.outMimeType == "image/jpeg"
            image = File.createTempFile("wallpaper-", if (jpeg) ".jpg" else ".png", folder)
            FileOutputStream(image).use { output ->
                check(oriented.compress(if (jpeg) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG, 92, output)) { NativeStrings.t(context, Msg.wallpaperWriteFailed) }
                output.fd.sync()
            }
            check(active()) { NativeStrings.t(context, Msg.commonActivityClosed) }
            val previous = ownedFile(preferences.getString("wallpaper_path", null))
            val settings = get()
            commit(true, image.absolutePath, settings["opacity"] as Double, settings["blur"] as Double, settings["cardTransparency"] as Double)
            saved = true
            previous?.delete()
            return get()
        } finally {
            source.delete()
            if (!saved) image?.delete()
            if (oriented !== decoded) oriented?.recycle()
            decoded?.recycle()
        }
    }
}
