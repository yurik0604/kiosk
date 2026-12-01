package com.example.kiosk.kiosk.rfid

/**
 * One bulk-rewrite group: every tag whose EPC word (at the pass's word pointer)
 * equals [match] gets [data] written there. Both are one 16-bit word as 4 hex
 * chars. Marshalled from Dart as `{match, data}`.
 */
data class EpcWordRewrite(val match: String, val data: String) {
    companion object {
        fun fromMap(map: Map<*, *>): EpcWordRewrite = EpcWordRewrite(
            match = map["match"] as? String
                ?: throw IllegalArgumentException("rewrite needs 'match'"),
            data = map["data"] as? String
                ?: throw IllegalArgumentException("rewrite needs 'data'"),
        )
    }
}
