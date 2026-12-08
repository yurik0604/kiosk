# kiosk

A new Flutter project.

## Running against a local backend

`./run-local.sh` points `.env.local`'s `BASE_URL` at this Mac's current LAN IP
and runs the kiosk with `ENV=local` (`--ip`, `--port`, `--no-run`, `-h`; other
args go to `flutter run`, e.g. `-d <device-id>`).

## Versioning and releases

- **Never edit `version:` in `pubspec.yaml` by hand.** Bump it with
  `./release.sh patch|minor|major|build` (`./release.sh undo` takes back a
  bump that isn't committed yet); the build number (Android's versionCode)
  must rise every release and can never be reused.
- Release APK: `./build-apk.sh` (needs the release keystore from
  `./setup-signing.sh`, done once).
- Details: [docs/RELEASING.md](docs/RELEASING.md).

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
