package com.example.kiosk.kiosk.rfid.vendors.sensormatic

/**
 * Gen2 singulation controls parsed from the channel `singulation` payload:
 * `{ session: Int(0..3), target: "dual"|"single", tagPopulation: Int? }`.
 *
 * These map to an LLRP `C1G2SingulationControl` (session, tag population) inside
 * the all-antennas `C1G2InventoryCommand` (see LlrpRoSpecBuilder). Their purpose
 * for the kiosk cart: with multiple **overlapping** antennas over one bucket, a
 * tag read by one antenna flips its Gen2 inventoried flag to **B** and goes
 * quiet — so the other antennas never re-report it and appear "inactive". A
 * short-persistence session (S0) reverts B→A immediately, and reader-managed
 * ("dual") singulation keeps the reader flipping the flag itself, so every
 * antenna keeps seeing the tag.
 *
 * ## Session encoding — verified against LTK
 *
 * `C1G2SingulationControl.session` is a `TwoBitField`. In `ltkjava-1.0.0.7`,
 * `TwoBitField.intValue()` reads **bit index 0 as the MSB** (empirically:
 * `set(0)` ⇒ value 2, `set(1)` ⇒ value 1). So to encode a session VALUE `v`
 * (0..3) we set bit 0 for the 0x2 component and bit 1 for the 0x1 component —
 * see [sessionField]. The `TwoBitField(String)` constructor is NOT used: it
 * parses the string as a decimal int and rejects "10"/"11" as out of range.
 */
data class SingulationSetting(
    /** Gen2 session 0..3 (S0..S3). */
    val session: Int,
    /** Reader-managed dual-target (true) vs. state-aware single-target (false). */
    val dualTarget: Boolean,
    /** Estimated tag population; null ⇒ omit (reader picks its default Q). */
    val tagPopulation: Int?,
) {
    companion object {
        /** Session used when the config omits singulation entirely (S0). */
        const val DEFAULT_SESSION = 0

        fun parseFrom(raw: Any?): SingulationSetting? {
            val map = raw as? Map<*, *> ?: return null
            val session = (map["session"] as? Number)?.toInt()?.coerceIn(0, 3) ?: DEFAULT_SESSION
            // "single" ⇒ state-aware single-target; anything else (incl. absent)
            // ⇒ reader-managed dual-target, the cart default.
            val dualTarget = (map["target"] as? String)?.lowercase() != "single"
            val tagPopulation = (map["tagPopulation"] as? Number)?.toInt()?.takeIf { it > 0 }
            return SingulationSetting(
                session = session,
                dualTarget = dualTarget,
                tagPopulation = tagPopulation,
            )
        }
    }
}
