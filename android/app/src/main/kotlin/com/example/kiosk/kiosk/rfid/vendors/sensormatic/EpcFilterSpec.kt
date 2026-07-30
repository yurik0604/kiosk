package com.example.kiosk.kiosk.rfid.vendors.sensormatic

/**
 * Reader-side EPC inventory filter parsed from the channel payload
 * (`epcFilter: { bitOffset: Int, pattern: String(hex) }`). Built into an LLRP
 * `C1G2Filter` so the reader keeps only tags whose EPC memory matches [pattern]
 * at [bitOffset], dropping the rest before they are reported.
 *
 * Null in the channel ⇒ no reader-side filter (parseFrom returns null).
 */
data class EpcFilterSpec(
    /** Bit offset into the EPC memory bank where matching begins. */
    val bitOffset: Int,
    /** Hex pattern (no 0x). Match length = pattern.length * 4 bits. */
    val pattern: String,
) {
    companion object {
        fun parseFrom(raw: Any?): EpcFilterSpec? {
            val map = raw as? Map<*, *> ?: return null
            val offset = (map["bitOffset"] as? Number)?.toInt() ?: return null
            var pattern = (map["pattern"] as? String)?.trim()?.uppercase() ?: return null
            // Defensive: tolerate a 0x prefix even though Dart already strips it.
            if (pattern.startsWith("0X")) pattern = pattern.substring(2)
            if (offset < 0 || pattern.isEmpty()) return null
            if (!pattern.all { it in '0'..'9' || it in 'A'..'F' }) return null
            return EpcFilterSpec(bitOffset = offset, pattern = pattern)
        }
    }
}
