package com.example.nfc_box

import android.nfc.cardemulation.HostApduService
import android.os.Bundle

class NdefHostApduService : HostApduService() {

    companion object {
        @Volatile
        var ndefBytes: ByteArray = ByteArray(0)

        @Volatile
        var isEnabled: Boolean = false

        private val SW_OK = byteArrayOf(0x90.toByte(), 0x00.toByte())
        private val SW_FILE_NOT_FOUND = byteArrayOf(0x6A.toByte(), 0x82.toByte())
        private val SW_WRONG_P1P2 = byteArrayOf(0x6A.toByte(), 0x86.toByte())
        private val SW_INS_NOT_SUPPORTED = byteArrayOf(0x6D.toByte(), 0x00.toByte())

        // NFC Forum Type 4 Tag Application AID: D2760000850101
        private val NDEF_AID = byteArrayOf(
            0xD2.toByte(), 0x76, 0x00, 0x00, 0x85.toByte(), 0x01, 0x01
        )

        // Capability Container (15 bytes): mapping v2.0, MLe=59, MLc=52, NDEF file E104, max 32767 bytes, read-only
        private val CAPABILITY_CONTAINER = byteArrayOf(
            0x00, 0x0F, // CCLEN = 15
            0x20,       // Mapping version 2.0
            0x00, 0x3B, // MLe = 59 bytes
            0x00, 0x34, // MLc = 52 bytes
            0x04,       // T = NDEF File Control TLV
            0x06,       // L = 6
            0xE1.toByte(), 0x04, // File ID = E104
            0x7F, 0xFF.toByte(), // Max NDEF size = 32767
            0x00,       // Read access: free
            0xFF.toByte()        // Write access: denied (read-only)
        )
    }

    private enum class SelectedFile {
        NONE,
        APP,
        CC,
        NDEF
    }

    private var selectedFile = SelectedFile.NONE

    override fun processCommandApdu(commandApdu: ByteArray?, extras: Bundle?): ByteArray {
        if (!isEnabled || commandApdu == null || commandApdu.size < 4) {
            return SW_FILE_NOT_FOUND
        }

        val cla = commandApdu[0].toInt() and 0xFF
        val ins = commandApdu[1].toInt() and 0xFF
        val p1 = commandApdu[2].toInt() and 0xFF
        val p2 = commandApdu[3].toInt() and 0xFF

        if (cla != 0x00) {
            return SW_INS_NOT_SUPPORTED
        }

        return when (ins) {
            0xA4 -> handleSelect(commandApdu, p1, p2)
            0xB0 -> handleReadBinary(commandApdu, p1, p2)
            else -> SW_INS_NOT_SUPPORTED
        }
    }

    private fun handleSelect(apdu: ByteArray, p1: Int, p2: Int): ByteArray {
        if (apdu.size < 5) return SW_WRONG_P1P2
        val lc = apdu[4].toInt() and 0xFF
        if (apdu.size < 5 + lc) return SW_WRONG_P1P2
        val data = apdu.copyOfRange(5, 5 + lc)

        // SELECT by AID
        if (p1 == 0x04 && p2 == 0x00) {
            return if (data.contentEquals(NDEF_AID)) {
                selectedFile = SelectedFile.APP
                SW_OK
            } else {
                SW_FILE_NOT_FOUND
            }
        }

        // SELECT by File ID (E103 = CC, E104 = NDEF)
        if (p1 == 0x00 && p2 == 0x0C && lc == 2) {
            return when {
                data[0] == 0xE1.toByte() && data[1] == 0x03.toByte() -> {
                    selectedFile = SelectedFile.CC
                    SW_OK
                }
                data[0] == 0xE1.toByte() && data[1] == 0x04.toByte() -> {
                    selectedFile = SelectedFile.NDEF
                    SW_OK
                }
                else -> SW_FILE_NOT_FOUND
            }
        }

        return SW_WRONG_P1P2
    }

    private fun handleReadBinary(apdu: ByteArray, p1: Int, p2: Int): ByteArray {
        val offset = (p1 shl 8) or p2
        val le = if (apdu.size >= 5) {
            val rawLe = apdu[4].toInt() and 0xFF
            if (rawLe == 0) 256 else rawLe
        } else {
            0
        }

        val source: ByteArray = when (selectedFile) {
            SelectedFile.CC -> CAPABILITY_CONTAINER
            SelectedFile.NDEF -> {
                val payload = ndefBytes
                val len = payload.size
                ByteArray(2 + len).apply {
                    this[0] = ((len ushr 8) and 0xFF).toByte()
                    this[1] = (len and 0xFF).toByte()
                    System.arraycopy(payload, 0, this, 2, len)
                }
            }
            else -> return SW_FILE_NOT_FOUND
        }

        if (offset > source.size) return SW_WRONG_P1P2
        val end = minOf(offset + le, source.size)
        val slice = source.copyOfRange(offset, end)
        return slice + SW_OK
    }

    override fun onDeactivated(reason: Int) {
        selectedFile = SelectedFile.NONE
    }
}
