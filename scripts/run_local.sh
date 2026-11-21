#!/usr/bin/env bash
#
# run_local.sh
#
# Run the kiosk app against a backend on this Mac. The script works out the
# Mac's current LAN IP and, if it changed, updates BASE_URL in .env.local
# (the scheme, port and path stay the same). Then it runs
# `flutter run --dart-define=ENV=local`.
#
# Usage:
#   ./scripts/run_local.sh                      # detect IP, update .env.local, run
#   ./scripts/run_local.sh -d R9ZY907EFZR       # extra args go to `flutter run`
#   IFACE=en1 ./scripts/run_local.sh            # use a specific network interface
#   HOST_IP=10.0.0.5 ./scripts/run_local.sh     # skip detection, use this IP
#   NO_RUN=1 ./scripts/run_local.sh             # update .env.local only

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT/.env.local"

# --- find flutter (PATH first, then fvm default) ----------------------------
if command -v flutter >/dev/null 2>&1; then
  FLUTTER=(flutter)
elif [[ -x "$HOME/fvm/default/bin/flutter" ]]; then
  FLUTTER=("$HOME/fvm/default/bin/flutter")
elif command -v fvm >/dev/null 2>&1; then
  FLUTTER=(fvm flutter)
else
  echo "error: flutter not found (not on PATH, no ~/fvm/default, no fvm)" >&2
  exit 1
fi

# --- detect the LAN IP ------------------------------------------------------
detect_ip() {
  local iface ip
  iface="${IFACE:-$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')}"
  if [[ -n "$iface" ]]; then
    ip="$(ipconfig getifaddr "$iface" 2>/dev/null || true)"
  fi
  # Fall back to the usual Wi-Fi / Ethernet interfaces.
  if [[ -z "${ip:-}" ]]; then
    for i in en0 en1 en2 en3 en4 en5; do
      ip="$(ipconfig getifaddr "$i" 2>/dev/null || true)"
      [[ -n "$ip" ]] && break
    done
  fi
  printf '%s' "${ip:-}"
}

IP="${HOST_IP:-$(detect_ip)}"
if [[ -z "$IP" ]]; then
  echo "error: could not detect a LAN IP. Connect to a network or set HOST_IP=<ip>." >&2
  exit 1
fi

# --- update BASE_URL in .env.local if needed --------------------------------
if [[ ! -f "$ENV_FILE" ]]; then
  echo "error: $ENV_FILE not found (copy .env.example to .env.local first)" >&2
  exit 1
fi

CURRENT_URL="$(grep -E '^BASE_URL=' "$ENV_FILE" | head -n1 | cut -d= -f2- || true)"
if [[ -z "$CURRENT_URL" ]]; then
  CURRENT_URL="http://localhost:8000"
fi

# Split the URL into scheme://host[:port][/path] and swap only the host.
if [[ "$CURRENT_URL" =~ ^([a-zA-Z][a-zA-Z0-9+.-]*://)([^/:]+)(:[0-9]+)?(/.*)?$ ]]; then
  SCHEME="${BASH_REMATCH[1]}"
  OLD_HOST="${BASH_REMATCH[2]}"
  PORT="${BASH_REMATCH[3]:-}"
  URL_PATH="${BASH_REMATCH[4]:-}"
else
  echo "error: could not parse BASE_URL '$CURRENT_URL' in $ENV_FILE" >&2
  exit 1
fi

NEW_URL="${SCHEME}${IP}${PORT}${URL_PATH}"

if [[ "$OLD_HOST" == "$IP" ]]; then
  echo "BASE_URL unchanged: $CURRENT_URL"
else
  TMP="$(mktemp)"
  trap 'rm -f "$TMP"' EXIT
  if grep -qE '^BASE_URL=' "$ENV_FILE"; then
    awk -v url="$NEW_URL" '
      !done && /^BASE_URL=/ { print "BASE_URL=" url; done = 1; next }
      { print }
    ' "$ENV_FILE" >"$TMP"
  else
    cat "$ENV_FILE" >"$TMP"
    printf 'BASE_URL=%s\n' "$NEW_URL" >>"$TMP"
  fi
  cat "$TMP" >"$ENV_FILE"   # keeps the file's permissions
  echo "BASE_URL updated: $CURRENT_URL -> $NEW_URL"
fi

# --- quick check that the backend answers (warning only) ---------------------
if command -v curl >/dev/null 2>&1; then
  if ! curl -s -o /dev/null --max-time 2 "$NEW_URL"; then
    echo "warning: nothing answered at $NEW_URL. Is the backend running on 0.0.0.0${PORT}?" >&2
  fi
fi

[[ -n "${NO_RUN:-}" ]] && exit 0

# --- run ----------------------------------------------------------------------
cd "$ROOT"
exec "${FLUTTER[@]}" run --dart-define=ENV=local "$@"
