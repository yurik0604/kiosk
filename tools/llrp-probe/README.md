# LLRP probe — Sensormatic IDX-4000 capability findings

Record of a live LLRP investigation (2026-07-28) that used standalone Java
probes built on the **same `ltkjava-1.0.0.7`** the app uses, to settle one
question: **does the IDX-4000 accept per-antenna TX power over LLRP?**

> The runnable `.java` probes were removed after the investigation; this file
> preserves the findings. To re-run a live test, recreate a probe against the
> `ltkjava` classpath below and call `LLRPConnector.transact(...)` — the classpath
> and message shapes are documented here.

## Findings (captured live against 192.168.68.58:5084, 2026-07-28)

**YES — the reader honors per-antenna power over LLRP.** The prior "it's
rejected" claim in the driver comments was an untested assumption.

| Probe | Result |
|---|---|
| `GET_READER_CAPABILITIES(All)` | `R_DeviceError` — reader does **not** report its `TransmitPowerLevelTable` (no dBm↔index map available from the reader). |
| `ADD_ROSPEC` + `AntennaConfiguration`/`RFTransmitter`, power index **0–64** | ✅ `M_Success` |
| Same, power index ≥ ~100 | ❌ `M_ParameterError` (index out of range) |
| Per-antenna **different** power in one ROSpec (ant1..ant4) | ✅ `M_Success` |
| `SET_READER_CONFIG` (persistent) + `AntennaConfiguration` | ✅ `M_Success` |

**Root cause of the earlier "rejection":** `RFTransmitter.ChannelIndex` and
`HopTableID` must be **`0`** (reader manages hopping). With them non-zero the
reader returns `M_ParameterError`; with them `0` the identical request with a
power index succeeds. (Confirmed independently by LLRP research — cf. sllurp
issue #118 "invalid HopTableID".)

**Consequences for the driver:**
- `TransmitPower` is an **index**, not dBm (per LLRP spec §12.2.6.2).
- The reader gives no power table, so map dBm→index ourselves. Verified-safe
  index range is **0–64** (clamp to 64).
- Build `AntennaConfiguration{ AntennaID, RFTransmitter{ TransmitPower=<idx>,
  ChannelIndex=0, HopTableID=0 } }` per antenna inside the
  `InventoryParameterSpec`.

## Classpath to recreate a probe (if needed later)

The probes were plain Java using LTK's `LLRPConnector.transact(msg, timeoutMs)`.
Classpath (all already in the Gradle/Maven caches the app build populates):

```sh
G=~/.gradle/caches/modules-2/files-2.1
LTK=$G/org.llrp/ltkjava/1.0.0.7/*/ltkjava-1.0.0.7.jar
MINA=$G/org.apache.mina/mina-core/1.1.7/*/mina-core-1.1.7.jar
JDOM=$G/jdom/jdom/1.0/*/jdom-1.0.jar
CLOG=$G/commons-logging/commons-logging/1.2/*/commons-logging-1.2.jar
SLF4J=$G/org.slf4j/slf4j-api/1.7.30/*/slf4j-api-1.7.30.jar
LOG4J=~/.m2/repository/log4j/log4j/1.2.12/log4j-1.2.12.jar
CP="$LTK:$MINA:$JDOM:$CLOG:$SLF4J:$LOG4J"

javac -cp "$CP" YourProbe.java
java  -cp ".:$CP" YourProbe 192.168.68.58 5084
```

To verify the EPC `C1G2Filter` on hardware (built but not yet live-tested): send
an `ADD_ROSPEC` whose `InventoryParameterSpec` carries an `AntennaConfiguration`
(AntennaID 0) with a `C1G2InventoryCommand` → `C1G2Filter` (see
`LlrpRoSpecBuilder.buildC1G2Filter`), then ENABLE+START and confirm non-matching
EPCs stop being reported.

> Note: rapid ADD/DELETE_ROSPEC loops can transiently stall this embedded
> reader; add small delays between transactions. If a run times out, wait a few
> seconds and retry.
