#!/bin/bash
set -euo pipefail

# Bump the app version in pubspec.yaml — the ONLY supported way to change it.
#
#   ./release.sh patch     1.53.0+54 -> 1.53.1+55
#   ./release.sh minor     1.53.0+54 -> 1.54.0+55
#   ./release.sh major     1.53.0+54 -> 2.0.0+55
#   ./release.sh build     1.53.0+54 -> 1.53.0+55   (rebuild, same version)
#   ./release.sh --check                            (verify, change nothing)
#   ./release.sh undo      1.53.1+55 -> 1.53.0+54   (take back an UNCOMMITTED bump)
#
# WHY A SCRIPT AND NOT A HAND EDIT
# ---------------------------------
# The build number is Android's versionCode / iOS's CFBundleVersion, and it is
# the one value in this repo that CANNOT be corrected after the fact:
#
#   * Android refuses to install a build whose versionCode is <= the installed
#     one. A forgotten bump means MDM-pushed upgrades are silently skipped.
#   * Play (should the kiosk ever ship there) permanently rejects a versionCode
#     it has already seen. There is no reset and no override.
#
# The field app (com.ivis.app) shipped 1.0.0 through 1.53.0 all as "+1"
# because the bump was manual and nobody did it. This script makes the
# increment automatic and one-way:
# every path through it raises the build number by exactly 1, and it refuses to
# run if that would produce a number that is not strictly greater than what git
# history has already seen.
#
# The semver part is yours to choose; the counter is not.
#
# UNDO
# ----
# `undo` restores the version line of the last commit, taking back every
# bump not yet committed (other pubspec edits are left alone). It is the one
# path that lowers the counter, so it is fenced:
#
#   * A committed bump is never undone: from then on the number is in history,
#     and may be in an APK on a tablet.
#   * A release APK already built with the bumped number blocks it. Undo and
#     bump again and that number would be reused for different code, and a
#     tablet holding the first APK would skip the second. To re-ship the same
#     version use `./release.sh build`; if the APK never left this Mac,
#     `./release.sh undo --force`.

cd "$(dirname "$0")"

PUBSPEC="pubspec.yaml"
# Play's hard ceiling. versionCode is a 32-bit int (max 2147483647) and Play
# reserves the headroom above this. Crossing it ends the app's update life.
MAX_VERSION_CODE=2100000000
# Warn well before the ceiling. At +1 per release this is unreachable, but a
# bad merge or a stray manual edit could jump the counter, and the only useful
# time to notice that is before the upload, not after.
WARN_VERSION_CODE=2000000000

die()  { printf '\n!!  %s\n' "$*" >&2; exit 1; }
say()  { printf '\n==> %s\n' "$*"; }

# ---------------------------------------------------------------------------
# Read the current version line. Anchored to the start of the line so the
# commentary above it (which mentions versions) can never be matched instead.
# ---------------------------------------------------------------------------
# awk, not `grep -m1 | sed`, for the SIGPIPE/pipefail reason noted above.
read_version() {
  awk '/^version: / && !seen { sub(/^version: /, ""); gsub(/[[:space:]]/, ""); print; seen = 1 }' "$PUBSPEC"
}

CURRENT="$(read_version)"
[ -n "$CURRENT" ] || die "No 'version:' line found in $PUBSPEC."

# Split 1.53.0+54 into name and number, and reject anything that is not exactly
# MAJOR.MINOR.PATCH+BUILD. A malformed version silently becomes versionCode 0
# in the APK, which Play accepts once and then locks you out of.
case "$CURRENT" in
  *+*) ;;
  *) die "Version '$CURRENT' has no '+<build-number>'. Expected MAJOR.MINOR.PATCH+BUILD." ;;
esac

NAME="${CURRENT%+*}"
BUILD="${CURRENT##*+}"

echo "$NAME"  | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' \
  || die "Version name '$NAME' is not MAJOR.MINOR.PATCH."
echo "$BUILD" | grep -qE '^[0-9]+$' \
  || die "Build number '$BUILD' is not a plain integer."

MAJOR="${NAME%%.*}"
REST="${NAME#*.}"
MINOR="${REST%%.*}"
PATCH="${REST##*.}"

# ---------------------------------------------------------------------------
# The safety net: the new build number must beat every build number this repo
# has ever committed — not just the current one. A branch that bumped the
# counter and merged, or a revert that moved it backwards, would otherwise let
# us re-emit a number Play has already consumed.
# ---------------------------------------------------------------------------
# NOTE on the awk: `grep -m1 | sed` reads more naturally here but cannot be
# used under `set -o pipefail`. grep -m1 exits the moment it matches, the
# upstream `git show` then dies on SIGPIPE (141), and pipefail promotes that to
# a pipeline failure — so a SUCCESSFUL match aborts the script with no message.
# (build-apk.sh documents the same trap for `strings | grep -c`.) awk consumes
# all of stdin, so nothing upstream is ever signalled.
highest_build_in_history() {
  {
    git log --format='%H' -- "$PUBSPEC" 2>/dev/null | while read -r sha; do
      git show "$sha:$PUBSPEC" 2>/dev/null \
        | awk '/^version: / && !seen { sub(/.*\+/, ""); gsub(/[[:space:]]/, ""); print; seen = 1 }'
    done
    echo "$BUILD"
  } | awk '/^[0-9]+$/' | sort -n | tail -1
}

# Rewrite only the anchored version line. A tmp file + mv keeps pubspec intact
# if this is interrupted; in-place sed on macOS would leave a partial write.
write_version() {
  local tmp
  tmp="$(mktemp)"
  awk -v new="version: $1" '
    !done && /^version: / { print new; done = 1; next }
    { print }
  ' "$PUBSPEC" > "$tmp"
  mv "$tmp" "$PUBSPEC"
  [ "$(read_version)" = "$1" ] \
    || die "Rewrite failed — $PUBSPEC still reads '$(read_version)'."
}

# The versionCode of the last release APK built here, empty when there is none.
# "unknown" when there is one but aapt2 (Android build-tools) can't be found.
built_apk_version_code() {
  local apk="build/app/outputs/flutter-apk/app-release.apk" sdk tools
  [ -f "$apk" ] || return 0
  sdk="$(awk -F= '/^sdk\.dir=/ { print $2 }' android/local.properties 2>/dev/null || true)"
  sdk="${sdk:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
  tools="$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -1)"
  if [ -z "$tools" ] || [ ! -x "$tools/aapt2" ]; then
    echo unknown
    return 0
  fi
  "$tools/aapt2" dump badging "$apk" 2>/dev/null \
    | awk -F"versionCode='" 'NF > 1 && !seen { split($2, a, "'"'"'"); print a[1]; seen = 1 }'
}

undo() {
  local force="${1:-}" committed committed_build apk_code
  case "$force" in
    ""|--force) ;;
    *) die "Usage: ./release.sh undo [--force]" ;;
  esac

  committed="$(git show "HEAD:$PUBSPEC" 2>/dev/null \
    | awk '/^version: / && !seen { sub(/^version: /, ""); gsub(/[[:space:]]/, ""); print; seen = 1 }')"
  [ -n "$committed" ] || die "No committed $PUBSPEC version to go back to."

  if [ "$committed" = "$CURRENT" ]; then
    die "Nothing to undo: $PUBSPEC matches the last commit ($CURRENT).
    A committed bump stays — its build number is in history and may be in an
    APK on a tablet. Only if that commit was never pushed or built:
      git reset --soft HEAD~1 && ./release.sh undo"
  fi

  committed_build="${committed##*+}"
  [ "$BUILD" -gt "$committed_build" ] \
    || die "$PUBSPEC ($CURRENT) is not ahead of the last commit ($committed), so
    this is not a release.sh bump. Fix the version line by hand."

  apk_code="$(built_apk_version_code)"
  if [ "$force" != "--force" ] && [ -n "$apk_code" ]; then
    if [ "$apk_code" = "unknown" ]; then
      die "A release APK exists but aapt2 can't read its versionCode, so it may
    carry the bumped number. If it never left this Mac: ./release.sh undo --force"
    elif [ "$apk_code" -gt "$committed_build" ]; then
      die "A release APK was already built with versionCode $apk_code.
    If it reached any tablet, reusing that number for other code makes the
    tablet skip the next build. To re-ship this version keep the bump
    (./release.sh build). If the APK never left this Mac:
      ./release.sh undo --force"
    fi
  fi

  write_version "$committed"
  say "$CURRENT  ->  $committed  (bump undone; the rest of $PUBSPEC untouched)"
  exit 0
}

say "Current version: $CURRENT  (versionName $NAME, versionCode $BUILD)"

HIGHEST="$(highest_build_in_history)"
if [ "$HIGHEST" -gt "$BUILD" ]; then
  die "pubspec has build $BUILD but git history already contains $HIGHEST.
    The counter moved BACKWARDS — probably a bad merge or a reverted bump.
    Set it to at least $((HIGHEST + 1)) before releasing; a reused
    versionCode is rejected by Play permanently."
fi

# --check: report and exit. Used by build-apk.sh so a release build cannot be
# produced from a version that is already inconsistent.
if [ "${1:-}" = "--check" ]; then
  echo "    highest build number in git history: $HIGHEST"
  echo "    OK — pubspec is at or above every committed build number."
  exit 0
fi

if [ "${1:-}" = "undo" ]; then
  [ $# -le 2 ] || die "Usage: ./release.sh undo [--force]"
  undo "${2:-}"
fi

[ $# -eq 1 ] || die "Usage: ./release.sh major|minor|patch|build|undo|--check"

NEW_BUILD=$((BUILD + 1))

case "$1" in
  major) NEW_NAME="$((MAJOR + 1)).0.0" ;;
  minor) NEW_NAME="$MAJOR.$((MINOR + 1)).0" ;;
  patch) NEW_NAME="$MAJOR.$MINOR.$((PATCH + 1))" ;;
  build) NEW_NAME="$NAME" ;;
  *) die "Unknown bump '$1'. Expected major|minor|patch|build|undo|--check." ;;
esac

if [ "$NEW_BUILD" -ge "$MAX_VERSION_CODE" ]; then
  die "Build number $NEW_BUILD is at or above Play's ceiling of $MAX_VERSION_CODE.
    Play will refuse this and every later upload for com.ivis.kiosk."
fi
if [ "$NEW_BUILD" -ge "$WARN_VERSION_CODE" ]; then
  printf '\n!!  WARNING: build number %s is approaching Play ceiling %s.\n' \
    "$NEW_BUILD" "$MAX_VERSION_CODE" >&2
fi

NEW_VERSION="$NEW_NAME+$NEW_BUILD"

write_version "$NEW_VERSION"

say "$CURRENT  ->  $NEW_VERSION"
cat <<EOF

    versionName  $NEW_NAME    (staff: Device info, sales' app_version, MDM)
    versionCode  $NEW_BUILD   (Android's upgrade check)

    Next:
      git commit -m "version: $NEW_NAME" pubspec.yaml   # the bump alone
      ./build-apk.sh        # prod APK for the kiosk tablets

    Wrong bump? ./release.sh undo  (before committing or building)

EOF
