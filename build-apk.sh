#!/bin/bash
set -euo pipefail

# Build the PROD release APK for the kiosk tablets, and refuse to hand over
# anything a tablet would not accept as an upgrade.
#
#   ./build-apk.sh
#
# Bump the version first with ./release.sh (see docs/RELEASING.md). The kiosk
# has no build flavors: the environment is the `ENV` dart-define, which picks
# .env.prod (API, Firebase) at runtime.
#
# Checks, in order:
#   1. release.sh --check — the build number never moved backwards.
#   2. A release keystore exists. The kiosk ships as an APK, so this key IS the
#      distribution key: Android only installs an upgrade signed with the same
#      key as the installed app, so a debug-signed build (different on every
#      Mac) can strand the fleet on a version that can't be upgraded in place.
#   3. The APK carries THIS build's Dart code (stamp check, below).
#   4. The APK declares pubspec's versionName/versionCode and is not signed
#      with the debug key.
#
# WHY THE STAMP CHECK EXISTS
# --------------------------
# Flutter compiles the Dart AOT snapshot to
#   build/app/intermediates/flutter/<variant>/jniLibs/<abi>/libapp.so
# but what lands in the APK is the output of the Android Gradle Plugin chain
# merge*JniLibFolders -> merge*NativeLibs -> strip*DebugSymbols. Those tasks
# can report UP-TO-DATE against a stale cache while Flutter recompiles
# correctly, so Gradle packages an OLD libapp.so and still exits 0 — no
# warning. The field app (com.ivis.app) shipped day-old Dart code this way.
#
# So: stamp each build (--dart-define=BUILD_STAMP, see
# lib/src/core/config/build_stamp.dart), then look for that stamp in the
# packaged snapshot. Missing means stale: drop the AGP native-lib
# intermediates and rebuild once. Still missing: fail rather than ship an
# unknown binary.

cd "$(dirname "$0")"

ENV_NAME="prod"
APK="build/app/outputs/flutter-apk/app-release.apk"
PROPS="android/key.properties"
STAMP="${ENV_NAME}-$(date -u +%Y%m%dT%H%M%SZ)-$(git rev-parse --short HEAD 2>/dev/null || echo nogit)"

die() { printf '\n!!  %s\n' "$*" >&2; exit 1; }
say() { printf '\n==> %s\n' "$*"; }

# flutter: PATH first, then the fvm default (same order as scripts/run_local.sh).
if command -v flutter >/dev/null 2>&1; then
  FLUTTER=(flutter)
elif [ -x "$HOME/fvm/default/bin/flutter" ]; then
  FLUTTER=("$HOME/fvm/default/bin/flutter")
elif command -v fvm >/dev/null 2>&1; then
  FLUTTER=(fvm flutter)
else
  die "flutter not found (not on PATH, no ~/fvm/default, no fvm)."
fi

# The newest Android build-tools, for aapt2 / apksigner (step 4). Optional:
# without them that step is skipped with a note.
build_tools() {
  local sdk
  sdk="$(awk -F= '/^sdk\.dir=/ { print $2 }' android/local.properties 2>/dev/null || true)"
  sdk="${sdk:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
  # Highest version directory; `sort -V` orders 36.0.0 after 35.0.0.
  find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -1
}

build() {
  "${FLUTTER[@]}" build apk --release \
    --dart-define=ENV="$ENV_NAME" \
    --dart-define=BUILD_STAMP="$STAMP"
}

# Is this build's stamp present in the Dart snapshot the APK actually ships?
# Checked on every ABI in the APK: a stale merge can affect one and not others.
#
# The .so MUST be extracted to a real file rather than piped in from `unzip -p`.
# `strings` parses the ELF when handed a path, but falls back to a raw byte scan
# on stdin — and that raw scan does NOT reliably surface Dart's string pool.
# Piping here yields a false "stale" verdict.
snapshot_is_current() {
  local tmp abi found=0 rc=0
  tmp="$(mktemp -d)"

  if unzip -o -q "$APK" 'lib/*/libapp.so' -d "$tmp"; then
    for abi in "$tmp"/lib/*/libapp.so; do
      [ -f "$abi" ] || continue
      found=1
      # `grep -c`, NOT `grep -q`, and the count is captured rather than tested
      # via the pipeline's status. Under `set -o pipefail`, `grep -q` exits on
      # the first match, `strings` dies on SIGPIPE (141), and pipefail turns
      # that into a FAILURE — a successful match would read as "stale".
      local hits
      hits="$(strings -a "$abi" | grep -cF "$STAMP" || true)"
      if [ "${hits:-0}" -gt 0 ]; then
        echo "  ✓ ${abi#"$tmp"/} contains stamp $STAMP"
      else
        echo "  ✗ ${abi#"$tmp"/} does NOT contain stamp $STAMP"
        rc=1
      fi
    done
  else
    echo "  ✗ could not read lib/*/libapp.so out of $APK"
    rc=1
  fi

  rm -rf "$tmp"
  # No libapp.so at all means the APK is not what we think it is.
  [ "$found" -eq 1 ] || rc=1
  return "$rc"
}

# Stale AGP task state survives config changes. Retry from clean
# intermediates rather than making that a manual step.
clean_intermediates() {
  rm -rf build/app/intermediates/merged_jni_libs \
         build/app/intermediates/merged_native_libs \
         build/app/intermediates/stripped_native_libs \
         build/app/intermediates/incremental
}

build_verified() {
  echo "==> Building $ENV_NAME release APK (stamp: $STAMP)"
  if ! build; then
    echo
    echo "!!  Gradle failed — clearing stale native-lib/incremental state and retrying once."
    echo
    clean_intermediates
    build
  fi

  echo "==> Verifying the APK carries THIS build's Dart snapshot"
  snapshot_is_current && return 0

  echo
  echo "!!  STALE DART SNAPSHOT DETECTED — the APK does not contain this build's code."
  echo "!!  Dropping the AGP native-lib intermediates and rebuilding once."
  echo
  clean_intermediates
  build

  echo "==> Re-verifying"
  snapshot_is_current && return 0

  die "STILL STALE after cleaning intermediates. NOT shipping this APK.
    Run 'flutter clean' and build again."
}

# ---------------------------------------------------------------------------
# 1. Version sanity.
# ---------------------------------------------------------------------------
say "Checking version consistency"
./release.sh --check || die "Version check failed — fix pubspec.yaml before building."

VERSION="$(awk '/^version: / && !seen { sub(/^version: /, ""); gsub(/[[:space:]]/, ""); print; seen = 1 }' pubspec.yaml)"
VERSION_NAME="${VERSION%+*}"
VERSION_CODE="${VERSION##*+}"
echo "    versionName $VERSION_NAME / versionCode $VERSION_CODE"

# ---------------------------------------------------------------------------
# 2. Signing. Without key.properties the Gradle config falls back to the debug
#    key; catch that before a full build.
# ---------------------------------------------------------------------------
say "Checking release signing config"
[ -f "$PROPS" ] || die "$PROPS not found — this APK would be signed with this
    Mac's DEBUG key, and tablets could only upgrade to builds from this Mac.
    Run ./setup-signing.sh once (and back up what it creates)."
echo "    ✓ $PROPS present"

[ -f .env.prod ] || die ".env.prod not found — the prod build reads its API and
    Firebase settings from it (see .env.example)."

# ---------------------------------------------------------------------------
# 3. Build, proving the APK holds this build's Dart code. Drop the native-lib
#    intermediates up front: the merge/strip tasks can reuse a stale libapp.so
#    even when Flutter recompiled. The stamp check stays as the backstop.
# ---------------------------------------------------------------------------
clean_intermediates
build_verified

# ---------------------------------------------------------------------------
# 4. What the APK actually declares. The pubspec is the intent; this is the
#    artifact.
# ---------------------------------------------------------------------------
say "Verifying the APK's version and signer"
TOOLS="$(build_tools)"
if [ -n "$TOOLS" ] && [ -x "$TOOLS/aapt2" ]; then
  BADGING="$("$TOOLS/aapt2" dump badging "$APK" 2>/dev/null || true)"
  APK_CODE="$(printf '%s\n' "$BADGING" | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p" | head -1)"
  APK_NAME="$(printf '%s\n' "$BADGING" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p" | head -1)"
  echo "    APK declares versionCode $APK_CODE / versionName $APK_NAME"
  [ "$APK_CODE" = "$VERSION_CODE" ] \
    || die "APK versionCode ($APK_CODE) != pubspec ($VERSION_CODE).
    Stale Gradle state. Run 'flutter clean' and rebuild."
  [ "$APK_NAME" = "$VERSION_NAME" ] \
    || die "APK versionName ($APK_NAME) != pubspec ($VERSION_NAME)."
  echo "    ✓ matches pubspec"
else
  echo "    aapt2 not found — skipping the version comparison."
fi

# apksigner, not jarsigner: with minSdk 30 the APK carries only the v2+
# signature schemes, which jarsigner cannot read.
if [ -n "$TOOLS" ] && [ -x "$TOOLS/apksigner" ]; then
  SIGNER="$("$TOOLS/apksigner" verify --print-certs "$APK" 2>/dev/null \
            | awk -F': ' '/certificate DN/ && !seen { print $2; seen = 1 }')"
  echo "    signed by: ${SIGNER:-unknown}"
  case "$SIGNER" in
    "") die "Could not read the APK's signer — it may be unsigned." ;;
    *"Android Debug"*)
      die "APK is DEBUG-SIGNED although $PROPS exists. Run 'flutter clean' and retry." ;;
    *) echo "    ✓ not the debug key" ;;
  esac
else
  echo "    apksigner not found — skipping the signer check."
fi

say "OK: $APK"
cat <<EOF

    $VERSION_NAME (versionCode $VERSION_CODE) — install on the tablets through
    the MDM, or: adb install -r $APK

    A tablet only takes an upgrade with a higher versionCode, so the next
    release must bump first: ./release.sh patch|minor|major|build

EOF
