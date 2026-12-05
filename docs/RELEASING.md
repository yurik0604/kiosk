# Releasing

How kiosk versions work, and how to build a release for the tablets. Same
scheme as the field app (`com.ivis.app`).

## The two version numbers

Both come from the one `version:` line in `pubspec.yaml`:

```yaml
version: 1.4.0+12
#        ^^^^^ ^^
#        |     build number
#        build name
```

| | build name (`1.4.0`) | build number (`12`) |
|---|---|---|
| Android | `versionName` | `versionCode` |
| Format | semver | **a single integer** |
| Seen by | staff (Device info), the backend (each sale's `app_version`), the MDM | Android's upgrade check |
| Rule | your choice | **must strictly increase, forever** |

The build number is a plain counter: +1 per release, whether the release is
major, minor or a rebuild. It is not derived from the semver; Google
[warns against](https://support.google.com/googleplay/android-developer/answer/17367361)
encoding one into the other.

**A versionCode can never be reused or lowered.** Android refuses to install
a build whose versionCode is `<=` the installed one, and it does so silently: an
MDM push just doesn't apply. That is why a script owns the bump.

## Releasing

### 1. Bump the version

Never edit `version:` in `pubspec.yaml` by hand.

```bash
./release.sh patch     # 1.4.0+12 -> 1.4.1+13   bug fixes
./release.sh minor     # 1.4.0+12 -> 1.5.0+13   new features
./release.sh major     # 1.4.0+12 -> 2.0.0+13   breaking changes
./release.sh build     # 1.4.0+12 -> 1.4.0+13   rebuild, same version
./release.sh --check   # verify only, change nothing
./release.sh undo      # take back a bump that isn't committed yet
```

Every path raises the build number by exactly 1. The script refuses to run if
git history already holds a higher build number than `pubspec.yaml` (a bad
merge or a reverted bump).

```bash
git commit -m "version: 1.5.0" pubspec.yaml
```

Commit `pubspec.yaml` alone, not `git commit -am`: that sweeps in every other
edit to tracked files and leaves new files out, so the version commit stops
matching what was released.

### Undo a bump

Bumped the wrong part, or not ready yet? Before committing:

```bash
./release.sh undo          # 1.5.0+13 -> 1.4.0+12
```

It restores the last commit's version line (every uncommitted bump at once)
and leaves the rest of `pubspec.yaml` alone. It refuses when:

- **the bump is committed.** From then on the number is in git history, and
  may be in an APK on a tablet. Only if that commit was never pushed or built:
  `git reset --soft HEAD~1 && ./release.sh undo`.
- **a release APK was already built with the bumped number.** Undo and bump
  again and that number would be reused for different code, and a tablet that
  got the first APK would skip the second. To re-ship the version keep the
  bump (`./release.sh build`); if the APK never left this Mac,
  `./release.sh undo --force`.

### 2. Build

```bash
./build-apk.sh
```

Builds the prod APK (`--dart-define=ENV=prod`, so it reads `.env.prod`) at
`build/app/outputs/flutter-apk/app-release.apk`, after checking that:

- the version is consistent (`./release.sh --check`);
- the release keystore exists (see Signing) and `.env.prod` is present;
- the APK carries **this** build's Dart code. Every build is stamped
  (`--dart-define=BUILD_STAMP=prod-<UTC time>-<commit>`,
  `lib/src/core/config/build_stamp.dart`) and the script finds the stamp in
  the packaged `libapp.so`. Gradle can package a stale snapshot and still
  succeed; the script then rebuilds once from clean intermediates, and fails
  rather than ship an unknown binary;
- the APK declares pubspec's versionName/versionCode and is not debug-signed.

### 3. Install

Push the APK through the MDM, or `adb install -r` it. Staff can confirm what a
tablet runs in **Menu → Device info** (App version and Build), and every sale
reports it to the backend as `app_version`.

## Signing

The kiosk ships as an APK, not through Play, so the release key **is** the
distribution key. Android only upgrades an installed app with a build signed
by the same key. One-time setup:

```bash
./setup-signing.sh
```

This creates two gitignored files:

- `android/release-keystore.jks`: the private key
- `android/key.properties`: its passwords

**Back both up off this machine, encrypted, immediately.** There is no reset:
without them no tablet can be upgraded in place again. Each would have to
uninstall the kiosk (losing its local data and login) and install a build
signed with a new key. Every machine that builds releases needs the same two
files.

Without `key.properties`, release builds fall back to the debug key so
`flutter run --release` keeps working; `build-apk.sh` refuses to build that
way.
