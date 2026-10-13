package com.rdcparasite.console

import org.json.JSONArray
import org.json.JSONObject

/** Iterate a nullable JSONArray without the length-check/?./!! ceremony at every call site. */
fun JSONArray?.objects(): List<JSONObject> =
    if (this == null) emptyList() else (0 until length()).map { getJSONObject(it) }

internal fun isStatus(args: List<String>) = args == listOf("status")
