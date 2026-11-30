package com.user.clipsync

import android.content.Context
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** Saved connection + tiny HTTP client for the Mac's Phone Sync server. */
class Mac(context: Context) {
    private val prefs = context.getSharedPreferences("clipsync", Context.MODE_PRIVATE)

    var address: String
        get() = prefs.getString("address", "") ?: ""
        set(v) = prefs.edit().putString("address", v.trim()).apply()

    var pin: String
        get() = prefs.getString("pin", "") ?: ""
        set(v) = prefs.edit().putString("pin", v.trim()).apply()

    val isConfigured get() = address.isNotBlank() && pin.isNotBlank()

    private fun base(): String {
        val a = address.trim().removeSuffix("/")
        return if (a.startsWith("http")) a else "http://$a"
    }

    /** Parses a QR like http://192.168.1.20:8080/?pin=123456 and saves it. */
    fun saveFromQr(raw: String): Boolean {
        return try {
            val uri = android.net.Uri.parse(raw.trim())
            val host = uri.host ?: return false
            val pin = uri.getQueryParameter("pin") ?: return false
            address = if (uri.port != -1) "$host:${uri.port}" else host
            this.pin = pin
            true
        } catch (e: Exception) {
            false
        }
    }

    /** Blocking – call off the main thread. Returns null on success, else an error message. */
    fun push(text: String): String? = try {
        val c = URL(base() + "/api/push").openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.connectTimeout = 4000
        c.readTimeout = 4000
        c.doOutput = true
        c.setRequestProperty("X-Pin", pin)
        c.setRequestProperty("Content-Type", "application/json")
        c.outputStream.use { it.write(JSONObject().put("text", text).toString().toByteArray()) }
        when (c.responseCode) {
            200 -> null
            401 -> "Wrong PIN – scan the QR again"
            429 -> "Too many attempts, wait a minute"
            else -> "Error ${c.responseCode}"
        }
    } catch (e: Exception) {
        "Can't reach the computer (Phone Sync on? same Wi‑Fi?)"
    }

    /** Blocking. Returns (pinned, history) or throws. */
    fun history(): Pair<List<String>, List<String>> {
        val c = URL(base() + "/api/history").openConnection() as HttpURLConnection
        c.connectTimeout = 4000
        c.readTimeout = 4000
        c.setRequestProperty("X-Pin", pin)
        when (c.responseCode) {
            200 -> {}
            401 -> error("Wrong PIN – scan the QR again")
            else -> error("Error ${c.responseCode}")
        }
        val json = JSONObject(c.inputStream.bufferedReader().readText())
        fun arr(k: String) = json.getJSONArray(k).let { a -> List(a.length()) { a.getString(it) } }
        return arr("pinned") to arr("history")
    }
}
