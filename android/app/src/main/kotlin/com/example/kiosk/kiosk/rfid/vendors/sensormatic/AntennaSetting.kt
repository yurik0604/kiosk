package com.example.kiosk.kiosk.rfid.vendors.sensormatic

/**
 * Per-antenna RF settings parsed from the Dart channel payload.
 *
 * The channel sends `antennas` as a map keyed by the antenna number *as a
 * string* → `{ enabled: Bool, power: Number?, rssiThreshold: Number? }`.
 * [powerDbm] and [rssiThreshold] are requests: power is mapped to the reader's
 * TransmitPower index and clamped; the IDX-4000 accepts per-antenna power via
 * LLRP (verified — see LlrpRoSpecBuilder).
 */
data class AntennaSetting(
    val antennaId: Int,
    val enabled: Boolean,
    val powerDbm: Double?,
    val rssiThreshold: Int?,
) {
    companion object {
        /**
         * Parse the channel `antennas` map into a list of [AntennaSetting],
         * ascending by antenna id. Returns an empty list when absent/empty —
         * callers treat that as "all antennas at the reader's own power".
         */
        @Suppress("UNCHECKED_CAST")
        fun parseList(raw: Any?): List<AntennaSetting> {
            val map = raw as? Map<*, *> ?: return emptyList()
            val out = ArrayList<AntennaSetting>(map.size)
            for ((key, value) in map) {
                val id = (key as? String)?.toIntOrNull()
                    ?: (key as? Number)?.toInt()
                    ?: continue
                val settings = value as? Map<*, *> ?: continue
                val enabled = settings["enabled"] as? Boolean ?: true
                val power = (settings["power"] as? Number)?.toDouble()
                val rssi = (settings["rssiThreshold"] as? Number)?.toInt()
                out += AntennaSetting(
                    antennaId = id,
                    enabled = enabled,
                    powerDbm = power,
                    rssiThreshold = rssi,
                )
            }
            out.sortBy { it.antennaId }
            return out
        }
    }
}
