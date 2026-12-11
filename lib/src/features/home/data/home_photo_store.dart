import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../core/logging/app_logger.dart';

final _log = AppLogger.instance;

final homePhotoStoreProvider = Provider<HomePhotoStore>((ref) {
  final store = HomePhotoStore();
  ref.onDispose(store.close);
  return store;
});

/// The home screen's photos, kept on the device: each is downloaded once
/// into the app's own folder and shown from there, so the home screen has its
/// photos offline too (from boot), and never waits on the network.
///
/// A photo's file name is derived from its URL. The backend gives every
/// upload a new URL, so a stored file never goes out of date; photos no
/// longer listed are deleted ([prune]).
class HomePhotoStore {
  HomePhotoStore({
    http.Client? client,
    Future<Directory> Function()? baseDirectory,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client(),
       _baseDirectory = baseDirectory ?? getApplicationSupportDirectory;

  final http.Client _client;
  final Future<Directory> Function() _baseDirectory;

  /// How long one download may take.
  final Duration timeout;

  Future<Directory>? _dir;

  Future<Directory> _folder() => _dir ??= () async {
    final base = await _baseDirectory();
    return Directory('${base.path}/home_photos').create(recursive: true);
  }();

  /// The stored copy of [url], downloading it first when it isn't stored yet.
  /// Null when it can't be fetched (offline, the CDN refused it): logged,
  /// tried again on the next call.
  Future<File?> ensure(Uri url) async {
    final file = File('${(await _folder()).path}/${fileNameFor(url)}');
    if (await file.exists() && await file.length() > 0) return file;
    try {
      final response = await _client.get(url).timeout(timeout);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        _log.w('HomePhotos: $url answered ${response.statusCode}');
        return null;
      }
      // Written aside, then renamed: a download cut short never shows as a
      // stored photo.
      final part = File('${file.path}.part');
      await part.writeAsBytes(response.bodyBytes, flush: true);
      return await part.rename(file.path);
    } on Exception catch (e) {
      _log.w('HomePhotos: could not download $url: $e');
      return null;
    }
  }

  /// Deletes every stored photo but those of [keep] (and any cut-short
  /// download).
  Future<void> prune(Iterable<Uri> keep) async {
    final names = {for (final url in keep) fileNameFor(url)};
    try {
      await for (final entry in (await _folder()).list()) {
        if (entry is! File) continue;
        final name = entry.uri.pathSegments.last;
        if (!names.contains(name)) await entry.delete();
      }
    } on FileSystemException catch (e) {
      _log.w('HomePhotos: could not tidy the stored photos: $e');
    }
  }

  void close() => _client.close();

  /// The stored file's name for [url]: a 64-bit FNV-1a hash of the URL, with
  /// the URL's image extension (so the format is visible on disk).
  static String fileNameFor(Uri url) {
    const prime = 0x100000001b3;
    var hash = 0xcbf29ce484222325;
    for (final unit in url.toString().codeUnits) {
      hash = (hash ^ unit) * prime;
    }
    final hex = hash.toUnsigned(64).toRadixString(16).padLeft(16, '0');
    final last = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
    final dot = last.lastIndexOf('.');
    final ext = dot == -1 ? '' : last.substring(dot + 1).toLowerCase();
    return '$hex.${_extensions.contains(ext) ? ext : 'img'}';
  }

  static const _extensions = {'jpg', 'jpeg', 'png', 'webp'};
}
