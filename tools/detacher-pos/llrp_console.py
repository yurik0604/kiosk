#!/usr/bin/env python3
"""Interactive LLRP console for live tests with Sensormatic (stdlib only).

Keeps ONE LLRP connection to the reader open, prints every message the reader
sends (decoded + hex), and lets you send standard or vendor-custom messages.
Everything is also appended to llrp_session.log for sharing with the vendor.

Stop the kiosk app first - the reader accepts only one LLRP client.

  python3 llrp_console.py 192.168.68.55

Commands (type `help` in the console):
  info                         GET_READER_CAPABILITIES + GET_READER_CONFIG
  inv <antenna> [seconds]      inventory on one antenna (0 = all), default 5 s
  custom <vendorPEN> <subtype> [hex]   CUSTOM_MESSAGE (type 1023)
  raw <msgType> [hex]          any LLRP message type with a raw hex payload
  frame <hex>                  send a complete pre-built LLRP frame as-is
  stop                         delete all ROSpecs (stops any inventory)
  quit
"""

from __future__ import annotations

import socket
import struct
import sys
import threading
import time
from datetime import datetime

LOG_FILE = "llrp_session.log"

MSG_NAMES = {
    1: "GET_READER_CAPABILITIES", 11: "GET_READER_CAPABILITIES_RESPONSE",
    2: "GET_READER_CONFIG", 12: "GET_READER_CONFIG_RESPONSE",
    3: "SET_READER_CONFIG", 13: "SET_READER_CONFIG_RESPONSE",
    14: "CLOSE_CONNECTION", 4: "CLOSE_CONNECTION_RESPONSE",
    20: "ADD_ROSPEC", 30: "ADD_ROSPEC_RESPONSE",
    21: "DELETE_ROSPEC", 31: "DELETE_ROSPEC_RESPONSE",
    22: "START_ROSPEC", 32: "START_ROSPEC_RESPONSE",
    23: "STOP_ROSPEC", 33: "STOP_ROSPEC_RESPONSE",
    24: "ENABLE_ROSPEC", 34: "ENABLE_ROSPEC_RESPONSE",
    61: "RO_ACCESS_REPORT", 62: "KEEPALIVE", 72: "KEEPALIVE_ACK",
    63: "READER_EVENT_NOTIFICATION", 64: "ENABLE_EVENTS_AND_REPORTS",
    100: "ERROR_MESSAGE", 1023: "CUSTOM_MESSAGE",
}

PARAM_NAMES = {
    177: "ROSpec", 178: "ROBoundarySpec", 179: "ROSpecStartTrigger",
    182: "ROSpecStopTrigger", 183: "AISpec", 184: "AISpecStopTrigger",
    186: "InventoryParameterSpec", 237: "ROReportSpec",
    238: "TagReportContentSelector", 240: "TagReportData", 241: "EPCData",
    246: "ReaderEventNotificationData", 256: "ConnectionAttemptEvent",
    287: "LLRPStatus", 288: "FieldError", 289: "ParameterError",
    1023: "Custom", 128: "UTCTimestamp", 129: "Uptime",
}

# TV parameter type -> value length in bytes (LLRP 1.0.1 §17.2.3)
TV_LEN = {1: 2, 2: 8, 3: 8, 4: 8, 5: 8, 6: 1, 7: 2, 8: 2, 9: 4, 10: 2,
          11: 2, 12: 2, 13: 12, 14: 2, 15: 2, 16: 4, 17: 2, 18: 4}
TV_NAMES = {1: "AntennaID", 6: "PeakRSSI", 7: "ChannelIndex", 8: "TagSeenCount",
            9: "ROSpecID", 13: "EPC-96", 14: "SpecIndex", 16: "AccessSpecID"}

ROSPEC_ID = 0x4B494F  # "KIO"


def out(line: str) -> None:
    stamped = f"[{datetime.now().strftime('%H:%M:%S.%f')[:-3]}] {line}"
    print(stamped, flush=True)
    with open(LOG_FILE, "a") as f:
        f.write(stamped + "\n")


# ---------------------------------------------------------------- encoding --

def tlv(ptype: int, body: bytes) -> bytes:
    return struct.pack(">HH", ptype & 0x3FF, 4 + len(body)) + body


def frame(msg_type: int, msg_id: int, payload: bytes) -> bytes:
    return struct.pack(">HII", (1 << 10) | msg_type, 10 + len(payload), msg_id) + payload


def rospec(antenna: int, seconds: float) -> bytes:
    """Same shape as the kiosk driver (LlrpRoSpecBuilder): ROSpec stop Null and
    one AISpec per antenna with a Duration stop. AntennaID 0, a ROSpec-level
    Duration stop and a Null AISpec stop crashed this reader's LLRP service."""
    antennas = [antenna] if antenna else [1, 2, 3, 4]
    per_ant_ms = max(int(seconds * 1000 / len(antennas)), 100)
    boundary = tlv(178, tlv(179, b"\x01")                      # start: immediate
                   + tlv(182, struct.pack(">BI", 0, 0)))        # stop: null
    ai_specs = b"".join(
        tlv(183, struct.pack(">HH", 1, ant)
            + tlv(184, struct.pack(">BI", 1, per_ant_ms))       # AI stop: duration
            + tlv(186, struct.pack(">HB", 1, 1)))               # C1G2 protocol
        for ant in antennas
    )
    # report every tag; AntennaID, ChannelIndex, PeakRSSI, FirstSeen, TagSeenCount
    report = tlv(237, struct.pack(">BH", 2, 1) + tlv(238, struct.pack(">H", 0x1E80)))
    return tlv(177, struct.pack(">IBB", ROSPEC_ID, 0, 0) + boundary + ai_specs + report)


# ---------------------------------------------------------------- decoding --

def decode_params(data: bytes, depth: int = 1) -> list[str]:
    lines, i, pad = [], 0, "  " * depth
    while i < len(data):
        if data[i] & 0x80:                                     # TV parameter
            t = data[i] & 0x7F
            n = TV_LEN.get(t)
            if n is None:
                lines.append(f"{pad}TV?{t} rest={data[i:].hex()}")
                break
            v = data[i + 1:i + 1 + n]
            name = TV_NAMES.get(t, f"TV{t}")
            if t == 6:
                val = str(struct.unpack(">b", v)[0])
            elif n in (1, 2, 4) and t != 13:
                val = str(int.from_bytes(v, "big"))
            else:
                val = v.hex().upper()
            lines.append(f"{pad}{name}={val}")
            i += 1 + n
            continue
        if len(data) - i < 4:
            lines.append(f"{pad}trailing={data[i:].hex()}")
            break
        t, ln = struct.unpack(">HH", data[i:i + 4])
        t &= 0x3FF
        body = data[i + 4:i + ln]
        name = PARAM_NAMES.get(t, f"Param{t}")
        if t == 287:                                           # LLRPStatus
            code, dlen = struct.unpack(">HH", body[:4])
            desc = body[4:4 + dlen].decode(errors="replace")
            lines.append(f"{pad}LLRPStatus code={code}{' (OK)' if code == 0 else ''} '{desc}'")
            lines += decode_params(body[4 + dlen:], depth + 1)
        elif t == 241:                                         # EPCData
            bits = struct.unpack(">H", body[:2])[0]
            lines.append(f"{pad}EPC={body[2:2 + (bits + 7) // 8].hex().upper()}")
        elif t == 256:
            lines.append(f"{pad}ConnectionAttemptEvent status={struct.unpack('>H', body[:2])[0]}"
                         " (0=success, else another client holds the reader)")
        elif t == 1023:
            vendor, sub = struct.unpack(">II", body[:8])
            lines.append(f"{pad}Custom vendor={vendor} subtype={sub} data={body[8:].hex()}")
        elif t in (240, 246, 289, 288, 177, 183, 237):
            lines.append(f"{pad}{name}")
            lines += decode_params(body, depth + 1)
        elif t in (128, 129):
            lines.append(f"{pad}{name}={int.from_bytes(body[:8], 'big')}")
        else:
            lines.append(f"{pad}{name} len={ln} {body.hex()}")
        i += max(ln, 4)
    return lines


# -------------------------------------------------------------- connection --

class Console:
    def __init__(self, host: str, port: int = 5084):
        self.sock = socket.create_connection((host, port), timeout=10)
        self.sock.settimeout(None)
        self.msg_id = 1000
        self.lock = threading.Lock()
        self.alive = True
        threading.Thread(target=self._rx, daemon=True).start()

    def send(self, msg_type: int, payload: bytes = b"") -> None:
        with self.lock:
            self.msg_id += 1
            f = frame(msg_type, self.msg_id, payload)
            self.sock.sendall(f)
        out(f">>> {MSG_NAMES.get(msg_type, f'type {msg_type}')} id={self.msg_id} {f.hex()}")

    def send_frame(self, f: bytes) -> None:
        with self.lock:
            self.sock.sendall(f)
        out(f">>> RAW FRAME {f.hex()}")

    def _recv_exact(self, n: int) -> bytes:
        buf = b""
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise ConnectionError("reader closed the connection")
            buf += chunk
        return buf

    def _rx(self) -> None:
        try:
            while self.alive:
                hdr = self._recv_exact(10)
                ver_type, length, mid = struct.unpack(">HII", hdr)
                mtype = ver_type & 0x3FF
                body = self._recv_exact(length - 10)
                name = MSG_NAMES.get(mtype, f"type {mtype}")
                if mtype == 62:                                # keep the link up
                    self.send(72)
                    continue
                extra = ""
                if mtype == 1023:
                    vendor, sub = struct.unpack(">IB", body[:5])
                    extra = f" vendor={vendor} subtype={sub} data={body[5:].hex()}"
                    body = b""
                out(f"<<< {name} id={mid} len={length}{extra}")
                try:
                    for line in decode_params(body):
                        out(line)
                except (struct.error, IndexError) as e:
                    out(f"    (decode failed: {e})")
                out(f"    hex: {(hdr + body).hex()}")
        except (ConnectionError, OSError) as e:
            if self.alive:
                out(f"!!! connection lost: {e}")
                self.alive = False

    def close(self) -> None:
        try:
            if self.alive:
                self.send(14)
                self.alive = False  # the reader closing the socket is now expected
                time.sleep(0.5)
        except OSError:
            pass
        finally:
            self.alive = False
            self.sock.close()


def parse_hex(s: str) -> bytes:
    return bytes.fromhex(s.replace(" ", "").replace(":", "")) if s else b""


def main() -> int:
    host = sys.argv[1] if len(sys.argv) > 1 else "192.168.68.55"
    out(f"=== connecting to {host}:5084 (log -> {LOG_FILE})")
    c = Console(host)
    time.sleep(1)  # let READER_EVENT_NOTIFICATION arrive
    print(__doc__.split("Commands", 1)[1])
    try:
        while c.alive:
            try:
                line = input("llrp> ").strip()
            except EOFError:
                break
            if not line:
                continue
            cmd, *args = line.split()
            try:
                if cmd in ("quit", "exit", "q"):
                    break
                elif cmd == "help":
                    print(__doc__.split("Commands", 1)[1])
                elif cmd == "info":
                    c.send(1, b"\x00")
                    time.sleep(1)
                    c.send(2, struct.pack(">HBHH", 0, 0, 0, 0))
                elif cmd == "stop":
                    c.send(21, struct.pack(">I", 0))
                elif cmd == "inv":
                    ant = int(args[0]) if args else 0
                    secs = float(args[1]) if len(args) > 1 else 5
                    c.send(21, struct.pack(">I", 0))
                    time.sleep(0.3)
                    c.send(20, rospec(ant, secs))
                    time.sleep(0.3)
                    c.send(24, struct.pack(">I", ROSPEC_ID))
                    out(f"--- inventory on antenna {ant or 'ALL'} for {secs}s ---")
                    time.sleep(secs + 1)
                    c.send(21, struct.pack(">I", 0))
                elif cmd == "custom":
                    vendor, sub = int(args[0], 0), int(args[1], 0)
                    data = parse_hex("".join(args[2:]))
                    c.send(1023, struct.pack(">IB", vendor, sub) + data)
                elif cmd == "raw":
                    c.send(int(args[0], 0), parse_hex("".join(args[1:])))
                elif cmd == "frame":
                    c.send_frame(parse_hex("".join(args)))
                else:
                    print("unknown command - type help")
                time.sleep(0.8)  # give replies a moment to print before the prompt
            except (ValueError, IndexError) as e:
                print(f"bad arguments: {e}")
    except KeyboardInterrupt:
        pass
    finally:
        out("=== closing")
        c.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
