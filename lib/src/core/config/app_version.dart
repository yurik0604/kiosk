import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The installed app's version, from pubspec's `version:` line as compiled
/// into the build (`versionName` / `versionCode` on Android). Only
/// `./release.sh` changes it — see docs/RELEASING.md.
class AppVersion {
  const AppVersion({required this.name, required this.buildNumber});

  /// `1.4.0` — what staff and the backend see.
  final String name;

  /// `12` — Android's versionCode: rises by one every release.
  final String buildNumber;

  /// `1.4.0+12`, the pubspec form; sent with each sale as `app_version`.
  String get full => buildNumber.isEmpty ? name : '$name+$buildNumber';

  @override
  String toString() => full;
}

/// Read once: it can't change while the app runs. Started at boot (main.dart)
/// so synchronous readers such as the sale snapshot find it resolved.
final appVersionProvider = FutureProvider<AppVersion>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return AppVersion(name: info.version, buildNumber: info.buildNumber);
});
