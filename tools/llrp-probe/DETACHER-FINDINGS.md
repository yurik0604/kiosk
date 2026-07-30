# Smart-detach investigation — Sensormatic IDKM-1000 detacher + IDX-4000 reader

Goal: after a paid checkout, let the customer detach **only the tags they paid
for**. This records a deep live investigation (2026-07-28/29) into how that
authorization actually works, what we ruled out, and the one piece still missing.

> TL;DR: the **reader** (not the detacher) is the brain. It reads the pressed
> tag's EPC through the detacher antenna, compares it against an **approved-EPC
> list it was loaded with**, and fires the detacher coil over 1-Wire only on a
> match. Loading that approved list into the reader uses a **proprietary
> Sensormatic channel** (LLRP custom message, vendor id **5342**, or MQTT). That
> one message format is the only missing piece — it is not public anywhere.

## Hardware architecture (confirmed)

```
Kiosk app ──LLRP/TCP:5084──►  IDX-4000-W1 reader (Impinj R2000, Linux fw 41.12_00)
                              │  • holds approved-EPC list
                              │  • reads pressed tag's EPC via the antenna
                              │  • compares EPC → list, decides authorize
                              │  • fires coil over 1-Wire
                              ├─ antenna coax (RF)  ─────────┐
                              └─ 1-Wire (same cable) ────────┤
                                                             ▼
                                        IDKM-1000 / "ILI Detacher2" (DUMB)
                                        • antenna (extends reader RF) + coil
                                        • insertion switch, LEDs, beeper
                                        • RS232 maint. port (config only)
                                        • NO reader chip, NO list, NO brain
```

The detacher has **no RFID reader inside** — only an antenna wired to the reader.
All read/compare/decide logic is in the reader. This is confirmed by Sensormatic
patent **US9460597B1**: POS sends purchased EPC/UPC → authorization system →
authorization code + approved list → detach station reads a tag and detaches
**only if its code is in the list**.

## Detacher facts (from the reader's Telnet "Detacher and 1-Wire Diagnostic Menu")

- Part Type `0x09` = **"ILI Detacher2"**, on reader **RF port 4**, 1-Wire.
- Serial `123A2511504219`, sw 005.04.00, boot 002.00.07, hw 003.00.00.
- Telemetry: **Detach Count = 905, Manual Detaches = 17**, **Dwell = 300 ms**,
  **Access Code = 1232**.
- Operating modes (LED): **green** = stand-alone (detaches anything); **amber**
  = RFID stand-alone (reads but detaches without external approval); **red** =
  **RFID normal — requires the reader to authorize each detach** (the mode the
  kiosk needs).
- Mode toggle: on the detacher's **1/2/3 buttons**, press **1-2-3-2**, ~1s
  pause, **1-2-3-2** again → toggles red↔amber. (Default access code 1-2-3-2.)

## Live tests + what they proved

| Test | Result | Conclusion |
|---|---|---|
| Amber mode, press tag | detaches freely | detacher coil fires locally; no host needed to *fire* |
| Red mode, press tag (no list loaded) | does NOT detach | reader gates on its approved list; empty list ⇒ deny |
| Pulse all 4 LLRP GPOs high | no detacher reaction | **GPIO is NOT the detach path** |
| Watch LLRP GPI on press | no transition | insertion switch is **not** a reader GPI (it's 1-Wire) |
| LLRP event monitor while pressing (red) | silence — no event, no tag report, no custom param | reader does **not** ask host per-press; it decides locally from the pre-loaded list (**Model B**) |
| Reader web/CGI API | only `sysconfig.cgi` key-value store; no detach action; MQTT/external cfg = "Access Denied" to `admin` | no web detach endpoint |
| Reader Telnet detacher menu | beep / LED / dwell / access-code / counts — **no host "detach now"** | menu is config+diagnostics only |
| Detacher's own RS232 (`/dev/cu.usbserial-140`) | **replies only at 115200**, single-byte responses (looked like baud-harmonic noise; not decoded) | its own port answers but protocol not cracked; likely a **maintenance** port, not the list-load channel |
| SSH (Dropbear) as `admin/USBB24` | **denied** | shell uses a different service account we don't have |
| `GET_READER_CAPABILITIES` (any) | `R_DeviceError`, empty caps | reader won't self-describe (same quirk as the power probe) |

## The only missing piece

**How the approved-EPC list is loaded into the reader.** Standard-LLRP
candidates not yet confirmed: an `ADD_ACCESSSPEC` (per-EPC op list) or a
Sensormatic `CUSTOM_MESSAGE`/`Custom` param (vendor **5342** = IANA PEN for
Sensormatic; NOTE: earlier notes said 21076 — that is WRONG, 21076 = Science
Museum of MN). MQTT (Paho) + protobuf are in the firmware, so the modern path
may be an MQTT "approved EPC" publish under a configurable Base Topic + Reader ID.

The exact format is **proprietary and not published** (web, forums, GitHub,
Stack Overflow, patents, IANA, FCC, JCI portal all checked). Getting it needs
ONE of:
1. Sensormatic/JCI integration spec (TrueVUE Reader Agent / IDX LLRP vendor def).
2. A **packet capture** (tcpdump port 5084, or the MQTT broker) while any real
   Sensormatic authorizer detaches once on this reader → decode the bytes.
3. The reader's **SSH service credentials** (not the web `admin` login) to read
   `ireader`/`iportal` config directly.

## Reader/firmware notes

- Model **IDX-4000-W1**, hostname `IDX-4000-W1-D32415`, fw **41.12_00**,
  Linux/BusyBox, Impinj **R2000** radio.
- Firmware OSS stack includes **Paho MQTT, protobuf-c, cJSON, mini-XML, curl,
  Dropbear/OpenSSH** — i.e. LLRP + MQTT + REST/JSON integration surfaces.
- **IP is DHCP and changes across reboots** (seen at .58, then .54). Re-discover
  before probing.
- **WATCHDOG HAZARD:** entering the Telnet menu option `r` (run diagnostic) stops
  `ireader`; the watchdog then force-reboots after ~60s. Repeated entry caused a
  reboot loop that once took the reader fully offline until a cold power-cycle.
  **Avoid the diagnostic menu**; use LLRP/HTTP only for routine work.

## Tools in this dir

- `DetacherProbe.java` — GPIO caps/state dump + GPO sweep + GPI watch (ruled out GPIO).
- `EventMonitor.java` — connect, enable all events, inventory, dump every
  reader-pushed message incl. Custom params (vendor 5342). Use during a tag press.
- `analyze_pcap.sh` — dissect a tcpdump capture; flags vendor id `0x000014de` (5342).
- `../detacher-serial/{listen,probe}.py` — passive + request/response probes of
  the detacher's own RS232 port (pyserial).

Classpath to build/run the Java probes: see the sibling `README.md`.
