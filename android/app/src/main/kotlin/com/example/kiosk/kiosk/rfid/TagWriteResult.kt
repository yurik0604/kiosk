package com.example.kiosk.kiosk.rfid

/**
 * Result of writing/deactivating one tag, keyed by EPC. Marshalled to Dart as a
 * plain map (see [toMap]) inside the `writeEpc` method-channel reply.
 */
data class TagWriteResult(
    val epc: String,
    val ok: Boolean,
    /** LLRP C1G2Write result code (0 = success) when known; app codes are negative. */
    val code: Int? = null,
    val message: String? = null,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "epc" to epc,
        "ok" to ok,
        "code" to code,
        "message" to message,
    )

    companion object {
        /** App-level "tag never singulated within the write window". */
        const val CODE_TAG_NOT_SEEN = -1

        /** App-level "reader not connected / no client". */
        const val CODE_NOT_CONNECTED = -2

        /** App-level "reader/driver doesn't support writes". */
        const val CODE_UNSUPPORTED = -3
    }
}
