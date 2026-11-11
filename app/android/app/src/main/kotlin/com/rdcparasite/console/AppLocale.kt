package com.rdcparasite.console

import android.content.Context
import java.util.Locale

/**
 * The app language preference shared with the Flutter side.
 *
 * Both layers persist one value in the `appearance` shared preferences (the same store as the
 * theme mode), so the app reads exactly what the settings page wrote and the native layer follows
 * the language the UI is already showing:
 *
 *  - `en` / `zh` / `ja`: that language, regardless of the device.
 *  - `system`: the device locales, Chinese or Japanese when the first one is either, else English.
 *
 * [load] is called from `MainActivity.onCreate` before the Flutter engine is configured, so the
 * first `getLanguage` call and the first notification channel already see the stored value.
 */
object AppLocale {
    const val PREFS = "appearance"
    const val KEY = "language"

    /** Fallback for a missing or unknown value: English is the default app language. */
    const val DEFAULT = "en"

    /** Every accepted preference, in settings display order (the last one means "follow system"). */
    val choices: List<String> = listOf("en", "zh", "ja", "system")

    /** Called after a successful [save]; runs on the saving thread, so post to main if needed. */
    val listeners: MutableSet<() -> Unit> = java.util.concurrent.CopyOnWriteArraySet()

    @Volatile
    private var applicationContext: Context? = null

    @Volatile
    private var cachedChoice: String? = null

    /** Reads the stored preference into memory; cheap and idempotent, so call it on every start. */
    fun load(context: Context) {
        val app = context.applicationContext ?: context
        applicationContext = app
        cachedChoice = read(app)
    }

    /** The process-wide application context once [load] ran, else null. */
    fun context(): Context? = applicationContext

    /** The raw preference (`en` / `zh` / `ja` / `system`), never resolved. */
    fun choice(context: Context? = null): String {
        cachedChoice?.let { return it }
        val app = context?.applicationContext ?: applicationContext ?: return DEFAULT
        return read(app).also { cachedChoice = it }
    }

    /** The concrete language to render native strings in: `en`, `zh` or `ja`. */
    fun resolved(context: Context? = null): String = when (choice(context)) {
        "zh" -> "zh"
        "ja" -> "ja"
        "en" -> "en"
        else -> systemLanguage(context)
    }

    /**
     * Validates and persists [value]. On success the notification channel names are refreshed in
     * the new language and [listeners] are notified; a rejected value or a failed disk commit
     * changes nothing and returns false.
     */
    fun save(context: Context?, value: String?): Boolean {
        val app = (context ?: applicationContext)?.applicationContext ?: return false
        if (value == null || value !in choices) return false
        val committed = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, value).commit()
        if (!committed) return false
        cachedChoice = value
        CaptureNotifications.refreshChannels(app)
        listeners.forEach { listener -> runCatching { listener() } }
        return true
    }

    private fun read(context: Context): String {
        val stored = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, DEFAULT)
        return if (stored != null && stored in choices) stored else DEFAULT
    }

    /** The first device locale's language when the preference is `system`; Chinese/Japanese win. */
    private fun systemLanguage(context: Context?): String {
        val language = runCatching {
            val locales = (context ?: applicationContext)?.resources?.configuration?.locales
            if (locales != null && locales.size() > 0) locales[0].language else null
        }.getOrNull() ?: Locale.getDefault().language
        return when (language) {
            "zh" -> "zh"
            "ja" -> "ja"
            else -> "en"
        }
    }
}
