/// Identifies the exact build a running binary came from, e.g.
/// `prod-20261205T101500Z-ac18b5b` (env, UTC build time, git commit).
///
/// Set by `build-apk.sh` via `--dart-define=BUILD_STAMP=...`. Its real job is
/// not display: it proves the Dart AOT snapshot packaged into an APK was
/// produced by *that* build. Flutter can compile a correct snapshot that never
/// reaches the APK — the Android Gradle Plugin's native-lib merge/strip tasks
/// can report UP-TO-DATE against a stale cache and package an old
/// `libapp.so` while the build succeeds. `build-apk.sh` looks for this string
/// in the built APK's `libapp.so` and fails the build if it is missing.
///
/// A `const` from `String.fromEnvironment`, so it is folded into the snapshot's
/// string pool where `strings(1)` can see it. It must stay referenced from
/// running code (the boot log, Device info) or the compiler drops it.
const String kBuildStamp = String.fromEnvironment(
  'BUILD_STAMP',
  defaultValue: 'local-dev',
);
