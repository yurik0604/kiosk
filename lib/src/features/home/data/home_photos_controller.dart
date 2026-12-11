import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_controller.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../kiosk/domain/kiosk_home_slides.dart';
import 'home_photo_store.dart';

/// The home screen's photos, ready to show: the stored copies of the kiosk's
/// `effective_home_slides` ([KioskHomeSlides.shown]: its own, its group's, or
/// the backend's default photos; [defaultHomePhotos] from an older backend
/// that sends none) — in display order. Only those already on the device, so
/// the panel never waits on a download; empty (none stored yet, e.g. a first
/// boot offline): the plain welcome panel.
///
/// Missing photos are downloaded in the background, whenever the list
/// changes and again when the network comes back; photos no longer listed
/// are deleted from the device once every listed one is stored.
final homePhotosProvider = NotifierProvider<HomePhotosController, List<File>>(
  HomePhotosController.new,
);

/// The default photos, as the backend lists them (`defaults/kiosk/home/` on
/// the images CDN). The backend sends them itself, in `effective_home_slides`,
/// to a kiosk with none of its own; these are for a backend that predates the
/// setting.
final defaultHomePhotos = List<Uri>.unmodifiable([
  for (var i = 1; i <= 3; i++)
    Uri.parse('https://images.guyde.org/defaults/kiosk/home/home-$i.jpg'),
]);

class HomePhotosController extends Notifier<List<File>> {
  /// The stored copies found so far, kept across rebuilds so a refreshed
  /// kiosk config doesn't blank the panel while it re-checks them.
  final Map<Uri, File> _stored = {};

  /// Bumped on every sync, so a slower earlier one stops when the list changes.
  int _generation = 0;

  @override
  List<File> build() {
    final slides = ref.watch(
      kioskControllerProvider.select(
        (s) => s.kiosk?.homeSlides ?? KioskHomeSlides.none,
      ),
    );
    final urls = slides.shown.isEmpty ? defaultHomePhotos : slides.shown;
    ref.listen(connectivityControllerProvider.select((s) => s.status), (
      previous,
      next,
    ) {
      if (next.isOnline && previous != next) unawaited(_sync(urls));
    });
    // After this build has returned: a sync sets [state].
    Future.microtask(() => _sync(urls));
    _stored.removeWhere((url, _) => !urls.contains(url));
    return _readyOf(urls);
  }

  List<File> _readyOf(List<Uri> urls) => [
    for (final url in urls) ?_stored[url],
  ];

  /// Stores every photo of [urls] not on the device yet, one after another,
  /// showing each as soon as it is; then tidies away photos no longer listed.
  Future<void> _sync(List<Uri> urls) async {
    final generation = ++_generation;
    final store = ref.read(homePhotoStoreProvider);
    var complete = true;
    for (final url in urls) {
      final file = await store.ensure(url);
      if (!ref.mounted || generation != _generation) return;
      if (file == null) {
        complete = false;
        continue;
      }
      if (_stored[url]?.path != file.path) {
        _stored[url] = file;
        state = _readyOf(urls);
      }
    }
    if (complete) await store.prune(urls);
  }
}
