package com.example.kiosk.kiosk.rfid

/**
 * Periodic "cart activation" duty cycle passed as `startInventory` arguments:
 * read for [readMs], pause for [idleMs], repeat.
 *
 * A null [DutyCycle] (no args, or [enabled] = false / non-positive windows)
 * means "read continuously" — the reader's historical behavior.
 */
data class DutyCycle(
    val readMs: Long,
    val idleMs: Long,
    val mode: Mode,
    /**
     * When true, clear the duplicate-suppression seen-set at the start of every
     * read window so a tag still physically present is re-reported once per
     * window. When false, dedup persists across the whole run (a tag seen in one
     * window stays suppressed in later windows). Only matters when the sink's
     * `preventDuplicates` is on; with dedup off, every read already re-reports.
     */
    val rereadOnCycle: Boolean,
) {
    enum class Mode {
        /** Host toggles START_ROSPEC / STOP_ROSPEC on a timer. Firmware-proof. */
        HOST,

        /** Reader self-cycles via an LLRP Periodic ROSpec start trigger. */
        NATIVE,
        ;

        companion object {
            fun fromId(id: String?): Mode = when (id) {
                "native" -> NATIVE
                else -> HOST
            }
        }
    }

    companion object {
        /**
         * Parse the `startInventory` argument map into a [DutyCycle], or null
         * when the map is absent/disabled/degenerate (→ continuous read).
         */
        fun fromArgs(args: Map<String, Any?>?): DutyCycle? {
            if (args == null) return null
            // `cycleActivation` is the current wire key; `enabled` is the legacy
            // name kept for backward compatibility with older payloads.
            val cycleActivation =
                args["cycleActivation"] as? Boolean ?: args["enabled"] as? Boolean ?: false
            if (!cycleActivation) return null
            val readMs = (args["readMs"] as? Number)?.toLong() ?: return null
            val idleMs = (args["idleMs"] as? Number)?.toLong() ?: return null
            if (readMs <= 0L || idleMs <= 0L) return null
            val mode = Mode.fromId(args["mode"] as? String)
            // Default true: re-reading a still-present tag each window is the
            // expected cart behavior. Explicit false preserves whole-run dedup.
            val rereadOnCycle = args["rereadOnCycle"] as? Boolean ?: true
            return DutyCycle(
                readMs = readMs,
                idleMs = idleMs,
                mode = mode,
                rereadOnCycle = rereadOnCycle,
            )
        }
    }
}
