#!/usr/bin/env python3
"""Probe: arm the IDKM-1000 detacher for one EPC via the Sensormatic reliancePOS
REST API (POS API Specification V0.99, Hybrid / DetachingOnly flow).

Flow:
  preflight (port open?) -> GET /posconfig/ -> POST /transaction/
  -> POST /transaction/detach-list/ {Products:[epc]} -> "PLACE TAG NOW"
  -> poll GET /transaction/ until Detached / *-Error / timeout
  -> DELETE /transaction/ (always, also on Ctrl-C) -> print summary

Stdlib only. Usage:
  python3 pos_detach_probe.py --host 192.168.68.54 --epc 30360371AC538247E8A09453
  python3 pos_detach_probe.py --https --port 9443 --user admin --password ...
"""

from __future__ import annotations

import argparse
import json
import socket
import ssl
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

TERMINAL_STATUSES = {"Detached", "Detached-Flip-Error", "Detached-Error", "Unknown"}


class PosClient:
    def __init__(self, base_url: str, user: str | None, password: str | None, timeout: float):
        handlers: list[urllib.request.BaseHandler] = []
        if user is not None:
            mgr = urllib.request.HTTPPasswordMgrWithDefaultRealm()
            mgr.add_password(None, base_url, user, password or "")
            handlers.append(urllib.request.HTTPDigestAuthHandler(mgr))
        if base_url.startswith("https"):
            # The reader ships a self-signed cert; this is a bench probe, not product code.
            ctx = ssl.create_default_context()
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
            handlers.append(urllib.request.HTTPSHandler(context=ctx))
        self._opener = urllib.request.build_opener(*handlers)
        self._base = base_url.rstrip("/")
        self._timeout = timeout

    def call(self, method: str, path: str, body: dict | None = None) -> tuple[int, object]:
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(
            self._base + path,
            data=data,
            method=method,
            headers={"Accept": "application/json", "Content-Type": "application/json"},
        )
        try:
            with self._opener.open(req, timeout=self._timeout) as resp:
                return resp.status, _decode(resp.read())
        except urllib.error.HTTPError as e:
            return e.code, _decode(e.read())


def _decode(raw: bytes) -> object:
    if not raw:
        return None
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return raw.decode(errors="replace")


def log(msg: str) -> None:
    print(f"[{datetime.now().strftime('%H:%M:%S')}] {msg}", flush=True)


def port_open(host: str, port: int) -> bool:
    try:
        with socket.create_connection((host, port), timeout=3):
            return True
    except OSError:
        return False


def find_product(status: object, epc: str) -> dict | None:
    if not isinstance(status, dict):
        return None
    for p in status.get("Products") or status.get("products") or []:
        if epc in (str(p.get("Epc", "")).upper(), str(p.get("ModifiedEpc", "")).upper()):
            return p
    return None


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="192.168.68.54")
    ap.add_argument("--port", type=int, default=None, help="default 8089 (http) / 9443 (https)")
    ap.add_argument("--https", action="store_true")
    ap.add_argument("--user", default=None, help="Digest auth user (from reliance_pos.cfg setup)")
    ap.add_argument("--password", default=None)
    ap.add_argument("--epc", default="30360371AC538247E8A09453")
    ap.add_argument("--pos-id", default="KIOSK-PROBE")
    ap.add_argument("--wait", type=float, default=90, help="seconds to wait for the detach")
    ap.add_argument("--set-mode", choices=["DetachingOnly", "Both"], default=None,
                    help="POST /posconfig/ mode then /exit/ (restarts the app) before the test")
    args = ap.parse_args()

    epc = args.epc.strip().upper()
    port = args.port or (9443 if args.https else 8089)
    base = f"{'https' if args.https else 'http'}://{args.host}:{port}"

    log(f"Preflight: TCP {args.host}:{port}")
    if not port_open(args.host, port):
        log("FAIL: port closed - the reliancePOS app is not running on this reader.")
        log("      Check /customer_apps via the web UI (External App Config) for")
        log("      reliance_pos.cfg; the app must be installed by Sensormatic/JCI.")
        return 2

    pos = PosClient(base, args.user, args.password, timeout=10)

    code, cfg = pos.call("GET", "/posconfig/")
    log(f"GET /posconfig/ -> {code}")
    print(json.dumps(cfg, indent=2) if isinstance(cfg, (dict, list)) else cfg)
    if code == 401:
        log("FAIL: 401 - pass --user/--password (HTTP Digest).")
        return 3

    if args.set_mode:
        conf = dict((cfg or {}).get("posconfig", {})) if isinstance(cfg, dict) else {}
        conf["mode"] = args.set_mode
        conf.setdefault("password", {})  # empty object = default access password 0
        code, body = pos.call("POST", "/posconfig/", {"posconfig": conf})
        log(f"POST /posconfig/ mode={args.set_mode} -> {code} {body or ''}")
        code, body = pos.call("POST", "/exit/")
        log(f"POST /exit/ -> {code}; waiting for the app to restart...")
        deadline = time.monotonic() + 60
        time.sleep(3)
        while time.monotonic() < deadline and pos.call("GET", "/posconfig/")[0] != 200:
            time.sleep(2)

    # Clear any leftover transaction from an earlier aborted run.
    code, _ = pos.call("DELETE", "/transaction/")
    log(f"DELETE /transaction/ (cleanup) -> {code}")

    txn_id = f"probe-{int(time.time())}"
    code, body = pos.call("POST", "/transaction/", {"Id": txn_id, "PosId": args.pos_id})
    log(f"POST /transaction/ Id={txn_id} -> {code} {body or ''}")
    if code not in (200, 204):
        return 4

    try:
        code, body = pos.call("POST", "/transaction/detach-list/", {"Products": [epc]})
        log(f"POST /transaction/detach-list/ [{epc}] -> {code} {body or ''}")
        if code not in (200, 204):
            return 5

        # Only needed in "Both" mode; the spec says Hybrid treats it as a no-op.
        code, body = pos.call("POST", "/transaction/detach-start/")
        log(f"POST /transaction/detach-start/ -> {code} {body or ''}")

        print("\n" + "=" * 60)
        print(f">>> PLACE THE TAG ON THE DETACHER NOW  (waiting {int(args.wait)}s)")
        print("=" * 60 + "\n", flush=True)

        last = None
        deadline = time.monotonic() + args.wait
        while time.monotonic() < deadline:
            code, st = pos.call("GET", "/transaction/")
            p = find_product(st, epc)
            snapshot = (code, json.dumps(p, sort_keys=True) if p else None,
                        json.dumps(st.get("Passbys") if isinstance(st, dict) else None))
            if snapshot != last:
                log(f"GET /transaction/ -> {code} product={p} passbys="
                    f"{st.get('Passbys') if isinstance(st, dict) else st}")
                last = snapshot
            if p and p.get("Status") in TERMINAL_STATUSES:
                log(f"RESULT: {p.get('Status')}")
                break
            time.sleep(0.5)
        else:
            log("RESULT: timeout - tag never reached a terminal status")
    except KeyboardInterrupt:
        log("Interrupted")
    finally:
        code, summary = pos.call("DELETE", "/transaction/")
        log(f"DELETE /transaction/ -> {code}")
        print(json.dumps(summary, indent=2) if isinstance(summary, (dict, list)) else summary)
        log(f"done at {datetime.now(timezone.utc).isoformat()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
