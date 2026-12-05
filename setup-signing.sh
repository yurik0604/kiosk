#!/bin/bash
set -euo pipefail

# Create the release keystore that signs the kiosk APK, plus the key.properties
# that android/app/build.gradle.kts reads. Run ONCE, then back the outputs up.
#
#   ./setup-signing.sh
#
# WHAT THIS PRODUCES
#   android/release-keystore.jks   the private key (gitignored)
#   android/key.properties         its passwords    (gitignored)
#
# BACK BOTH UP SOMEWHERE THAT IS NOT THIS MACHINE, TODAY.
#
# The kiosk ships as an APK straight to the tablets (MDM / adb), not through
# Play, so there is no Play App Signing safety net: this keystore IS the
# distribution key. Android only installs an upgrade signed with the same key
# as the installed app. Lose it and no tablet can ever be upgraded in place —
# each one must uninstall the kiosk (losing its local data and login) and
# install a build signed with a new key.

cd "$(dirname "$0")"

KEYSTORE="android/release-keystore.jks"
PROPS="android/key.properties"
ALIAS="release"
# ~27 years: the key must outlive every tablet the kiosk will run on (and Play,
# should the kiosk ever go there, requires validity past 2033-10-22).
VALIDITY_DAYS=10000

die() { printf '\n!!  %s\n' "$*" >&2; exit 1; }
say() { printf '\n==> %s\n' "$*"; }

command -v keytool >/dev/null 2>&1 \
  || die "keytool not found. It ships with the JDK — check that java is on PATH."

# Never silently replace an existing key: overwriting it would make every
# already-published build un-updatable.
[ -f "$KEYSTORE" ] && die "$KEYSTORE already exists. Refusing to overwrite it.
    This is the key that signs every kiosk build. If you truly mean to replace
    it, move the old one aside by hand first — and be sure no build signed with
    it is installed on any tablet."
[ -f "$PROPS" ] && die "$PROPS already exists. Refusing to overwrite it."

say "Creating a release keystore for com.ivis.kiosk"
cat <<'EOF'

    You will be asked for a password. Use a strong one and store it in a
    password manager — it cannot be recovered or reset.
    The same password is used for both the store and the key.

    The identity prompts (name, org, city, country) appear in the certificate.
    Real values are fine; they are not shown to users.

EOF

# -storetype pkcs12 is the modern, portable format. Omitting it yields the
# proprietary JKS type and a deprecation warning on every build.
keytool -genkeypair \
  -v \
  -keystore "$KEYSTORE" \
  -storetype pkcs12 \
  -keyalg RSA \
  -keysize 2048 \
  -validity "$VALIDITY_DAYS" \
  -alias "$ALIAS"

[ -f "$KEYSTORE" ] || die "keytool did not produce $KEYSTORE."

# Read the password back so it can be written into key.properties. keytool has
# already validated it against the keystore we just made.
say "Confirm the keystore password so it can be written to $PROPS"
printf '    Password: '
read -rs STORE_PASS
printf '\n'

# Verify before persisting: a wrong password here surfaces as a confusing
# Gradle failure much later.
echo "$STORE_PASS" | keytool -list -keystore "$KEYSTORE" -storetype pkcs12 >/dev/null 2>&1 \
  || die "That password does not open $KEYSTORE. Re-run and try again."

# storeFile is relative to android/, matching rootProject.file() in the Gradle
# config. umask keeps the secrets off other accounts on this machine.
( umask 077; cat > "$PROPS" <<EOF
storePassword=$STORE_PASS
keyPassword=$STORE_PASS
keyAlias=$ALIAS
storeFile=release-keystore.jks
EOF
)

unset STORE_PASS

# Belt and braces: .gitignore already covers these, but a committed key is
# unrecoverable once pushed, so verify rather than assume.
say "Checking both files are ignored by git"
for f in "$KEYSTORE" "$PROPS"; do
  if git check-ignore -q "$f" 2>/dev/null; then
    echo "    ✓ $f is gitignored"
  else
    die "$f is NOT gitignored. Fix android/.gitignore before committing anything."
  fi
done

say "Done"
cat <<EOF

    Created:
      $KEYSTORE
      $PROPS

    BACK THESE UP NOW, off this machine, somewhere encrypted.
    Without them no tablet can be upgraded in place again.

    Next:  ./build-apk.sh

EOF
