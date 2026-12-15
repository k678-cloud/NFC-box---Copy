package com.example.nfc_box

import android.content.ComponentName
import android.nfc.NfcAdapter
import android.nfc.cardemulation.CardEmulation
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val HCE_CHANNEL = "com.example.nfc_box/hce"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HCE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startEmulation" -> {
                        val bytes = call.argument<ByteArray>("ndefBytes")
                        if (bytes == null) {
                            result.error("INVALID_ARGS", "ndefBytes is required", null)
                            return@setMethodCallHandler
                        }
                        NdefHostApduService.ndefBytes = bytes
                        NdefHostApduService.isEnabled = true
                        val adapter = NfcAdapter.getDefaultAdapter(this)
                        if (adapter != null) {
                            val cardEmulation = CardEmulation.getInstance(adapter)
                            cardEmulation?.setPreferredService(
                                this,
                                ComponentName(this, NdefHostApduService::class.java)
                            )
                        }
                        result.success(true)
                    }
                    "stopEmulation" -> {
                        NdefHostApduService.isEnabled = false
                        NdefHostApduService.ndefBytes = ByteArray(0)
                        val adapter = NfcAdapter.getDefaultAdapter(this)
                        if (adapter != null) {
                            val cardEmulation = CardEmulation.getInstance(adapter)
                            cardEmulation?.unsetPreferredService(this)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
