# Sensormatic IDX-4000 — RFID Settings Guide

An accurate, verified reference for the RFID air-protocol settings exposed by the
Sensormatic IDX-4000 reader: **singulation algorithm**, **session**, **RF mode**,
and the **LLRP protocol version**.

> **Reader family note:** The IDX-4000 is a Tyco/Sensormatic (Johnson Controls)
> reader — **not** an Impinj-chipset reader. However, *Dual/Single Target
> singulation*, *Session 0–3*, and *RF Mode* are **EPC Gen2 air-protocol
> concepts** defined by the GS1 Gen2 spec (Impinj documents them most
> thoroughly). Your reader exposes the same standard knobs.

> **Per-antenna TX power IS settable over LLRP — verified.** A live LLRP probe
> against the reader (2026-07-28, using the same `ltkjava` the app uses)
> confirmed the IDX-4000 **accepts** per-antenna power via
> `AntennaConfiguration → RFTransmitter{ TransmitPower }` inside the
> `InventoryParameterSpec`. See [`tools/llrp-probe/README.md`](../../tools/llrp-probe/README.md).
> Two rules make it work:
> 1. **`ChannelIndex` and `HopTableID` must be `0`** (reader manages hopping).
>    Non-zero values are what previously caused `M_ParameterError` — the old
>    "firmware rejects power" claim was an untested assumption.
> 2. **`TransmitPower` is a table INDEX, not dBm.** The reader does not report
>    its `TransmitPowerLevelTable`, but the empirically-valid index range is
>    **0–64**; the driver maps dBm→index linearly over 0–30 dBm and clamps.
>
> The app now sends per-antenna power from `rfid_config.antennas` (see below).

> **Gen2 session + target ARE pushed over LLRP.** The app sends a
> `C1G2SingulationControl` (session 0–3) inside the all-antennas
> `C1G2InventoryCommand`, from `rfid_config.singulation` (`{ session, target }`).
> Default is **S0 + dual target** (the cart profile). This is what makes several
> **overlapping** antennas over one bucket all keep reporting a tag: under a
> long-persistence session the first antenna to read a tag flips its Gen2
> inventoried flag to **B** and the tag goes quiet, so the other antennas seem
> "inactive"; **S0** reverts B→A immediately and **dual** (state-unaware) lets the
> reader keep re-reading, so every antenna sees the tag. If a reader/firmware
> rejects the singulation control, the driver falls back to the reader's own
> session config and warns (`RF_SINGULATION_REJECTED`). **RF-mode** remains a
> reader-side web-UI setting.
>
> **Multi-antenna note:** listing multiple antennas in one `AISpec` with a `Null`
> stop trigger is the spec-correct way to inventory them all — per LLRP §6.1/§10.2.2
> the reader runs N×M antenna inventory operations across every listed antenna
> (the *order/dwell* is reader-defined, but not *whether* they run). "Only one
> antenna reads" is a **session/overlap** effect (above), not an AISpec-structure
> problem.

---

## 1. Singulation Algorithm — Dual Target vs. Single Target

"Singulation" is how the reader isolates one tag at a time out of many (via the
Gen2 **Q / slotted-Aloha** anti-collision algorithm). Every Gen2 tag holds an
**inventoried flag** with two states: **A** and **B**. A tag powers up in **A**;
when read, it flips to **B**. "Target" = which state(s) the reader queries.

| Mode | What it does | Behavior |
|---|---|---|
| **Single Target** | Queries only **A**-state tags. Once a tag is read (→ B), it goes quiet for the session's persistence period. | Each tag reported ~once per persistence window. Fewer re-reads; better for **large/dynamic** populations. |
| **Dual Target** | Reads all **A** tags → flips them to B → reads all **B** tags → flips back to A → repeats. | Continuously "ping-pongs" tags. Generates **many reads per tag**; session persistence has *no effect*. Best for **small/static** populations. |

**When to use which — for a kiosk cart:**

- **Dual Target** → best with a **small number of items** near the reader that you
  want re-confirmed constantly (a self-checkout basket is a small, static
  population). Maximizes read confidence per tag.
- **Single Target** → best for a **gate/portal** with high tag throughput where you
  only need to see each item entering once, and re-reading the same tag hundreds
  of times is wasteful.
- Some readers also offer **Single Target with Reset/Suppression** — reads B-state
  tags and resets them to A, useful to control re-read timing with long-persistence
  sessions (S2/S3).

**Recommendation for a checkout cart:** **Dual Target** (small static population →
highest per-tag read reliability).

---

## 2. Default Session [0, 1, 2, 3]

The session sets **how long a tag "remembers" it was read** (persistence of the B
flag) before it will answer again. Only relevant with **Single Target** — under
Dual Target the reader forces the flag back itself.

| Session | Persistence of B state | Best for |
|---|---|---|
| **S0** | **None** — resets to A the instant the tag loses power; while powered it flips A↔B every round. | Conveyors, tolling, single reader, **fast re-reads** of tags moving through. |
| **S1** | **Short, finite (~min 500 ms)** — auto-reverts B→A after ~0.5–5 s *even while powered*. | Fast periodic re-reads with one reader; moderate populations. |
| **S2** | **Long** — refreshed while powered; resets to A only after power is lost long enough. | **Large tag populations**, slower throughput — read each tag once and keep it quiet. |
| **S3** | **Long** — same as S2, but an independent flag. | **Multiple readers** operating in the same space without interfering with each other's inventory. |

**Rule of thumb (spec / Impinj):** if `(tag count ÷ reader read rate) > 0.5 s`,
you must use **S2 or S3** for reliability — S0/S1 revert too fast and you'll
re-read the same tags forever while missing others.

**When to use which — for a kiosk cart:**

- **Small cart, Dual Target:** **Session doesn't matter** — pick **S0** (default).
  Dual Target overrides persistence.
- **If you switch to Single Target with more items:** use **S2** so each item is
  reported once and stays quiet — cleaner cart list, less duplicate churn.
- **S3:** only if you have **another reader nearby** and want the two not to fight
  over the same tags.

**Recommendation:** **S0** if running Dual Target; **S2** if running Single Target.

---

## 3. RF Mode [0, 1, 2, 3]

RF Mode (a.k.a. Reader Mode / link profile) sets the **radio link parameters**
between reader and tag — modulation, data rate, and receiver sensitivity. It's a
**speed vs. sensitivity + interference-immunity** trade-off. Lower-numbered "fast"
modes read quickly but are noise-sensitive; higher "Dense Reader" modes read
slower but tolerate interference and pull in weak/hard-to-read tags.

General pattern for a 0–3 index set:

| RF Mode | Characteristic | Best for |
|---|---|---|
| **0** | Fastest link rate, lowest sensitivity, **least** interference immunity | Few tags, close range, **no** nearby readers, need max speed |
| **1** | Fast, balanced | General-purpose, isolated reader |
| **2** | **Dense Reader (e.g. M4)** — higher sensitivity, lower rate | Multiple readers nearby; harder-to-read tags |
| **3** | **Dense Reader (e.g. M8)** — highest sensitivity, lowest rate | Noisiest environments; weakest/most-difficult tags |

**Critical rule for Dense Reader modes:** if you run **multiple readers in
proximity**, *all* of them must be in a Dense Reader mode. One reader in a
fast/"multi-interrogator" mode will spray interference and degrade throughput for
every reader around it.

**When to use which — for a kiosk cart:**

- **Single kiosk, isolated, small basket:** a **faster mode (0 or 1)** is fine and
  gives snappier reads.
- **Store with several kiosks/readers side-by-side, or metal/liquid nearby, or
  tags reading inconsistently:** move to **mode 2 or 3** (Dense Reader) for
  sensitivity + interference immunity.
- Impinj-family readers offer an **AutoSet** mode that auto-cycles RF modes; if the
  IDX-4000 exposes an equivalent "auto/dense deep-scan" option, that's the safest
  default. On the plain 0–3 scale, **start at 1 and move up to 2/3 if reads are
  dropping or other readers are present.**

**Recommendation:** Start at **RF Mode 1**. Go to **2 (or 3)** if you have multiple
readers, RF-hostile surroundings (metal shelving/liquids), or missed reads.

---

## 4. LLRP Protocol: 1.0.1 → upgrade to 1.1?

| | LLRP 1.0.1 | LLRP 1.1 |
|---|---|---|
| Ratified | Aug 2007 | Oct 2010 |
| Nature | Errata/bug-fix release of 1.0 | Genuine **feature upgrade** |
| Air-protocol support | Older Gen2 | Gen2 **v1.2.0** features |
| Compatibility | — | **Backward-compatible with 1.0.1** |

**Should you upgrade? For this kiosk: no benefit, and a small risk — stay on
1.0.1.** Reasoning:

1. **The code only uses core LLRP 1.0-era parameters** — `ROSpec`, `AISpec`,
   `InventoryParameterSpec`, `ROReportSpec`, `PeriodicTriggerValue`. All exist
   identically in both versions. **None** of the 1.1-only additions are used.
2. **1.1's value is the Gen2 v1.2.0 air features** (extended tag operations, newer
   security/access commands). This kiosk does continuous inventory (EPC reads)
   only — none of that is touched.
3. The driver already documents that the **IDX-4000 firmware rejects standard
   parameters** (`AntennaConfiguration`, per-antenna power →
   `M_ParameterError` / `M_OverflowParameter`). Bumping the protocol version won't
   unlock those — that's firmware-locked, not version-gated.
4. 1.1 *is* backward-compatible, so upgrading wouldn't break anything — but it
   gains nothing for this workload while introducing a config change to validate on
   the device.

**Verdict:** Keep **1.0.1** unless a future feature needs Gen2 v1.2.0 tag
operations (e.g., advanced tag writing/access). Not "worth the upgrade" for
read-only cart inventory.

---

## TL;DR — recommended settings for a self-checkout cart

(small, static tag population)

| Setting | Recommendation | Why |
|---|---|---|
| **Singulation** | **Dual Target** | Small static population → max per-tag read reliability |
| **Session** | **S0** (with Dual Target) / **S2** if you switch to Single Target | Dual Target ignores persistence; S2 avoids duplicate churn otherwise |
| **RF Mode** | **1** (→ 2/3 if multiple readers or RF-hostile / missed reads) | Balanced; step up for interference immunity |
| **LLRP** | **Stay on 1.0.1** | Only core params used; 1.1 adds Gen2 v1.2.0 features not used here |

> **Caveat:** These behaviors are defined by the **GS1 EPC Gen2 spec** and
> documented most precisely by **Impinj**; the IDX-4000 is a Sensormatic/Tyco
> reader, so the exact RF-mode index numbers and available session/search options
> should be confirmed against the **IDX-4000 manual (FCC ID BVCUHIDX1801)** or the
> **Johnson Controls/Sensormatic docs** — a vendor can label or number its RF modes
> differently from Impinj's table.

---

## 5. Reader-side EPC filter (`mask`) — drop non-matching tags at the reader

The `rfid_config.mask` field configures an **LLRP `C1G2Filter`**: the reader
matches a bit pattern against each tag's EPC memory and **drops non-matching
tags before reporting them** — saving RF airtime and host CPU. This is a coarse,
air-protocol bit match; it is *complementary* to the app-side prefix/barcode
filter (`group_filter_step`), which decodes the EPC and matches GS1 company
prefixes precisely.

**Format of the `mask` string:**

| Value | Meaning |
|---|---|
| `""` (empty) | No reader-side filter. |
| `"0x30"` | Match hex `0x30` at the default offset (bit 32 = start of EPC data). Keeps only tags whose EPC begins with `0x30` (SGTIN-96 header). |
| `"48:0x0614141"` | Match hex `0614141` starting at bit offset 48. |

- The **`0x` prefix is the expected syntax** (how filters are conventionally
  written) but optional — bare hex (`"30"`) is also accepted.
- The pattern is **nibble-aligned**; its bit length = `hex.length × 4`.
- **Offset 32** is the default because the first 32 bits of the EPC bank are the
  CRC (16) + PC (16) words; EPC data starts at bit 32.

**Mixed GS1 encodings caveat:** a single `C1G2Filter` matches ONE contiguous bit
pattern, and multiple filters combine as **AND** (not OR). There is no single
short prefix that means "any GS1 scheme," and the company prefix sits at
different offsets in SGTIN-96 vs SGTIN-198. So for mixed encodings, pick the
mask that fits your **dominant** encoding and let the app-side filter do the
precise, multi-standard merchandise matching. Don't rely on the reader mask
alone to allow *all* your encodings.

**Fallback:** if the reader ever rejects the `C1G2Filter`, the driver retries
without it (app-side filtering still applies) and emits an `RF_FILTER_REJECTED`
warning. Verified against this reader: the IDX-4000 accepts the
`AntennaConfiguration` that carries the filter (same path as per-antenna power).

## Sources

- [Understanding EPC GEN 2 Search Modes and Sessions — atlasRFIDstore](https://www.atlasrfidstore.com/rfid-insider/understanding-epc-gen-2-search-modes-and-sessions/)
- [Understanding EPC Gen2 Search Modes and Sessions — Impinj Support](https://support.impinj.com/hc/en-us/articles/202756158-Understanding-EPC-Gen2-Search-Modes-and-Sessions)
- [What Reader Mode, Session, and Search Mode should I use? — Impinj Support](https://support.impinj.com/hc/en-us/articles/360017167239-What-Reader-Mode-Session-and-Search-Mode-should-I-use-for-my-application)
- [Optimizing Tag Throughput Using ReaderMode — Impinj Support](https://support.impinj.com/hc/en-us/articles/202756368-Optimizing-Tag-Throughput-Using-ReaderMode)
- [Impinj R700 Reader Modes (RF Modes) — Impinj Support](https://support.impinj.com/hc/en-us/articles/1500003045181-Impinj-R700-Reader-Modes-RF-Modes)
- [How to Tune RFID Configurations Using Session and Modulation Parameters — SDG Systems](https://www.sdgsystems.com/post/how-to-tune-rfid-configurations-using-session-and-modulation-parameters)
- [LLRP 1.1 Standard (GS1 EPCglobal)](https://www.gs1.org/sites/default/files/docs/epc/llrp_1_1-standard-20101013.pdf)
- [LLRP 1.0.1 Standard (GS1 EPCglobal)](https://www.gs1.org/sites/default/files/docs/epc/llrp_1_0_1-standard-20070813.pdf)
- [IDX-4000 UHF RFID Reader User Manual (FCC ID BVCUHIDX1801)](https://fccid.io/BVCUHIDX1801/User-Manual/User-Manual-4002907)
