#!/bin/bash
set -euo pipefail

# Run the kiosk (ENV=local) against the backend on THIS machine's LAN IP.
#
#   ./run-local.sh                  update .env.local if the IP changed, then flutter run
#   ./run-local.sh -d <device-id>   any extra args are passed through to flutter run
#   ./run-local.sh --ip 10.0.0.5    use this IP instead of auto-detecting it
#   ./run-local.sh --port 8001      backend port (default: keep the one in .env.local)
#   ./run-local.sh --no-run         only update .env.local, don't launch
#
# WHY
# ---
# A tablet can't reach `localhost` on the Mac, so .env.local points BASE_URL at
# the Mac's LAN IP. DHCP hands out a new IP every so often and the kiosk then
# silently fails to reach the API. This keeps BASE_URL in sync with the current
# IP; scheme, port and path are preserved, only the host changes.
#
# Only an IP or `localhost` host is rewritten — a real hostname in BASE_URL
# (e.g. a tunnel) is left alone, since that was set deliberately.
#
# Same interface as the field app's run-local.sh. IFACE=en1 picks the network
# interface to read the IP from.

cd "$(dirname "$0")"

ENV_FILE=".env.local"
IP=""
PORT=""
RUN=1
FLUTTER_ARGS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --ip)     IP="${2:?--ip needs a value}"; shift 2 ;;
    --port)   PORT="${2:?--port needs a value}"; shift 2 ;;
    --no-run) RUN=0; shift ;;
    -h|--help) sed -n '4,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)        FLUTTER_ARGS+=("$1"); shift ;;
  esac
done

die() { echo "✗ $*" >&2; exit 1; }

# --- Locate flutter: PATH, then the fvm default, then fvm itself --------------
if command -v flutter >/dev/null 2>&1; then
  FLUTTER=(flutter)
elif [ -x "$HOME/fvm/default/bin/flutter" ]; then
  FLUTTER=("$HOME/fvm/default/bin/flutter")
elif command -v fvm >/dev/null 2>&1; then
  FLUTTER=(fvm flutter)
else
  FLUTTER=()
fi

# --- Detect the LAN IP -------------------------------------------------------
# Prefer IFACE, then the interface carrying the default route (Wi-Fi or
# Ethernet, whichever is active), then the usual macOS interfaces.
detect_ip() {
  local iface ip i
  if [ "$(uname)" = "Darwin" ]; then
    iface="${IFACE:-$(route -n get default 2>/dev/null | awk '/interface:/ {print $2}')}"
    for i in $iface en0 en1 en2 en3 en4 en5; do
      ip="$(ipconfig getifaddr "$i" 2>/dev/null || true)"
      [ -n "$ip" ] && { echo "$ip"; return; }
    done
  else
    ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<NF;i++) if ($i=="src") print $(i+1)}')"
    [ -n "$ip" ] && { echo "$ip"; return; }
  fi
  return 1
}

if [ -z "$IP" ]; then
  IP="$(detect_ip)" || die "Could not detect a LAN IP. Connected to a network? Pass --ip <addr>."
fi

# --- Ensure .env.local exists --------------------------------------------------
if [ ! -f "$ENV_FILE" ]; then
  cp .env.example "$ENV_FILE"
  echo "• Created $ENV_FILE from .env.example — fill in its FIREBASE_* values for push"
fi

CURRENT_URL="$(grep -E '^BASE_URL=' "$ENV_FILE" | tail -1 | cut -d= -f2- || true)"
[ -n "$CURRENT_URL" ] || CURRENT_URL="http://localhost:8000"

# Split scheme://host[:port][/path]
SCHEME="${CURRENT_URL%%://*}"
REST="${CURRENT_URL#*://}"
HOSTPORT="${REST%%/*}"
URL_PATH=""
[ "$REST" != "$HOSTPORT" ] && URL_PATH="/${REST#*/}"
HOST="${HOSTPORT%%:*}"
CUR_PORT=""
[ "$HOSTPORT" != "$HOST" ] && CUR_PORT="${HOSTPORT#*:}"
PORT="${PORT:-${CUR_PORT:-8000}}"

if ! [[ "$HOST" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ || "$HOST" == "localhost" ]]; then
  echo "• BASE_URL host '$HOST' is a hostname, not an IP — leaving $ENV_FILE unchanged."
  NEW_URL="$CURRENT_URL"
else
  NEW_URL="${SCHEME}://${IP}:${PORT}${URL_PATH}"
fi

# --- Write it back if it changed ---------------------------------------------
if [ "$NEW_URL" = "$CURRENT_URL" ]; then
  echo "✓ BASE_URL unchanged: $NEW_URL"
else
  tmp="$(mktemp)"
  if grep -qE '^BASE_URL=' "$ENV_FILE"; then
    awk -v url="$NEW_URL" '!done && /^BASE_URL=/ {print "BASE_URL=" url; done = 1; next} {print}' "$ENV_FILE" > "$tmp"
  else
    { cat "$ENV_FILE"; echo "BASE_URL=$NEW_URL"; } > "$tmp"
  fi
  # cat, not mv: keeps the env file's own permissions.
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
  echo "✓ BASE_URL updated: $CURRENT_URL → $NEW_URL"
fi

# --- Warn (don't fail) if the backend isn't up --------------------------------
if command -v curl >/dev/null 2>&1; then
  if curl -s -o /dev/null --max-time 2 "$NEW_URL"; then
    echo "✓ Backend reachable at $NEW_URL"
  else
    echo "⚠ Backend not reachable at $NEW_URL — is it running and bound to 0.0.0.0 (not 127.0.0.1)?"
  fi
fi

[ "$RUN" -eq 1 ] || exit 0

[ ${#FLUTTER[@]} -gt 0 ] || die "flutter not found (not on PATH, no ~/fvm/default, no fvm)."

# .env.local is a bundled asset, so a full `flutter run` (not hot reload) is
# what picks up a changed BASE_URL.
exec "${FLUTTER[@]}" run --dart-define=ENV=local ${FLUTTER_ARGS[@]+"${FLUTTER_ARGS[@]}"}
