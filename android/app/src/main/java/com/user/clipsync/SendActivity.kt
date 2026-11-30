package com.user.clipsync

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import kotlin.concurrent.thread

/**
 * Invisible activity behind "Send to computer" in the text-selection menu and share sheet.
 */
class SendActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val text = (intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
            ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT))?.toString()

        val app = applicationContext
        val mac = Mac(app)
        val ui = Handler(Looper.getMainLooper())
        fun toast(m: String) = ui.post { Toast.makeText(app, m, Toast.LENGTH_SHORT).show() }

        when {
            text.isNullOrBlank() -> {}
            !mac.isConfigured -> {
                toast("Open Clip Sync and scan the QR code first")
                startActivity(Intent(this, MainActivity::class.java))
            }
            else -> thread { toast(mac.push(text) ?: "Sent to computer ✓") }
        }
        finish()
    }
}
