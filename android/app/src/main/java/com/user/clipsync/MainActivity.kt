package com.user.clipsync

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { AppTheme { Surface(Modifier.fillMaxSize()) { Screen() } } }
    }
}

@Composable
fun AppTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val ctx = LocalContext.current
    val scheme = when {
        Build.VERSION.SDK_INT >= 31 -> if (dark) dynamicDarkColorScheme(ctx) else dynamicLightColorScheme(ctx)
        dark -> darkColorScheme()
        else -> lightColorScheme()
    }
    MaterialTheme(colorScheme = scheme, content = content)
}

@Composable
fun Screen() {
    val ctx = LocalContext.current
    val mac = remember { Mac(ctx) }
    val scope = rememberCoroutineScope()

    var address by remember { mutableStateOf(mac.address) }
    var pin by remember { mutableStateOf(mac.pin) }
    var text by remember { mutableStateOf("") }
    var pinned by remember { mutableStateOf(emptyList<String>()) }
    var history by remember { mutableStateOf(emptyList<String>()) }
    var status by remember { mutableStateOf<String?>(null) }
    var showManual by remember { mutableStateOf(!mac.isConfigured) }

    fun toast(m: String) = Toast.makeText(ctx, m, Toast.LENGTH_SHORT).show()

    fun refresh() {
        if (!mac.isConfigured) return
        scope.launch {
            try {
                val (p, h) = withContext(Dispatchers.IO) { mac.history() }
                pinned = p; history = h; status = "Connected to ${mac.address}"
            } catch (e: Exception) {
                status = e.message ?: "Can't reach the computer"
            }
        }
    }

    fun save() { mac.address = address; mac.pin = pin }

    fun scanQr() {
        val options = GmsBarcodeScannerOptions.Builder()
            .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
            .build()
        GmsBarcodeScanning.getClient(ctx, options).startScan()
            .addOnSuccessListener { code ->
                if (mac.saveFromQr(code.rawValue ?: "")) {
                    address = mac.address; pin = mac.pin; showManual = false
                    toast("Connected settings saved")
                    refresh()
                } else toast("That QR isn't from Clip Sync")
            }
            .addOnFailureListener { toast("Scan failed: ${it.message}") }
    }

    LaunchedEffect(Unit) { refresh() }

    LazyColumn(
        modifier = Modifier.fillMaxSize().safeDrawingPadding(),
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        item {
            Text("Clip Sync", style = MaterialTheme.typography.headlineMedium)
            Text(
                "Send text to your computer’s clipboard",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }

        // Connection
        item {
            Card(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Connection", style = MaterialTheme.typography.titleMedium)
                    Text(
                        status ?: if (mac.isConfigured) "Saved: ${mac.address}" else "Not connected",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Button(onClick = { scanQr() }, modifier = Modifier.fillMaxWidth()) {
                        Text("Scan QR code from computer")
                    }
                    TextButton(onClick = { showManual = !showManual }) {
                        Text(if (showManual) "Hide manual entry" else "Enter manually")
                    }
                    if (showManual) {
                        OutlinedTextField(
                            value = address, onValueChange = { address = it },
                            label = { Text("Address (192.168.1.20:8080)") },
                            singleLine = true, modifier = Modifier.fillMaxWidth()
                        )
                        OutlinedTextField(
                            value = pin, onValueChange = { pin = it },
                            label = { Text("PIN") }, singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                            modifier = Modifier.fillMaxWidth()
                        )
                        OutlinedButton(
                            onClick = { save(); refresh() },
                            modifier = Modifier.fillMaxWidth()
                        ) { Text("Save & connect") }
                    }
                }
            }
        }

        // Send
        item {
            Card(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Send to computer", style = MaterialTheme.typography.titleMedium)
                    OutlinedTextField(
                        value = text, onValueChange = { text = it },
                        label = { Text("Text") }, minLines = 2,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Button(
                        enabled = text.isNotBlank(),
                        onClick = {
                            save()
                            scope.launch {
                                val err = withContext(Dispatchers.IO) { mac.push(text) }
                                if (err == null) { toast("Sent ✓"); text = ""; refresh() } else toast(err)
                            }
                        },
                        modifier = Modifier.fillMaxWidth()
                    ) { Text("Send") }
                    Text(
                        "Tip: select text in any app → ⋮ menu → “Send to computer”",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
        }

        // History
        item {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text("Computer clipboard", style = MaterialTheme.typography.titleMedium)
                TextButton(onClick = { refresh() }) { Text("Refresh") }
            }
        }
        if (pinned.isEmpty() && history.isEmpty()) {
            item {
                Text(
                    "Nothing yet. Tap Refresh once connected.",
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
        items(pinned) { ClipCard("📌 $it", it) }
        items(history) { ClipCard(it, it) }
    }
}

@Composable
fun ClipCard(label: String, value: String) {
    val ctx = LocalContext.current
    Card(
        modifier = Modifier.fillMaxWidth().clickable {
            val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("clip", value))
            Toast.makeText(ctx, "Copied", Toast.LENGTH_SHORT).show()
        },
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)
    ) {
        Text(
            label,
            modifier = Modifier.padding(14.dp),
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.bodyMedium
        )
    }
}
