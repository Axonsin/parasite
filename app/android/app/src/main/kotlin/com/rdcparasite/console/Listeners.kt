package com.rdcparasite.console

import android.util.Log

/**
 * Fan out to in-process listeners. All listeners are own-repo closures, so a throw is a bug we
 * want in logcat — but it must neither kill the remaining listeners nor the periodic caller.
 */
inline fun <T> notifyAll(listeners: Iterable<T>, tag: String, block: (T) -> Unit) {
    for (listener in listeners) {
        try {
            block(listener)
        } catch (e: Exception) {
            Log.w(tag, "listener failed", e)
        }
    }
}
