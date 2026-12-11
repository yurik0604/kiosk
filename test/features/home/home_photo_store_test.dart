import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk/src/features/home/data/home_photo_store.dart';

void main() {
  late Directory base;
  late List<Uri> requests;
  late Map<String, http.Response Function()> served;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('home_photos_test');
    requests = [];
    served = {};
  });

  tearDown(() => base.delete(recursive: true));

  HomePhotoStore store() => HomePhotoStore(
    client: MockClient((request) async {
      requests.add(request.url);
      final respond = served[request.url.toString()];
      return respond == null ? http.Response('', 404) : respond();
    }),
    baseDirectory: () async => base,
  );

  final a = Uri.parse('https://images.guyde.org/acme/main/home/a.jpg');
  final b = Uri.parse('https://images.guyde.org/acme/main/home/b.webp');

  test('downloads a photo once, then serves the stored copy', () async {
    served['$a'] = () => http.Response.bytes([1, 2, 3], 200);
    final photos = store();

    final first = await photos.ensure(a);
    expect(first, isNotNull);
    expect(await first!.readAsBytes(), [1, 2, 3]);
    expect(first.path, endsWith('.jpg'));

    final again = await photos.ensure(a);
    expect(again!.path, first.path);
    expect(requests, [a], reason: 'stored: not downloaded again');
  });

  test(
    'a photo that cannot be fetched is not stored, and is tried again',
    () async {
      final photos = store();
      expect(await photos.ensure(a), isNull);
      served['$a'] = () => http.Response.bytes([9], 200);
      expect(await photos.ensure(a), isNotNull);
      expect(requests, [a, a]);
    },
  );

  test('an empty answer is not stored', () async {
    served['$a'] = () => http.Response.bytes([], 200);
    expect(await store().ensure(a), isNull);
  });

  test('prune keeps the listed photos and deletes the rest', () async {
    served['$a'] = () => http.Response.bytes([1], 200);
    served['$b'] = () => http.Response.bytes([2], 200);
    final photos = store();
    final keep = (await photos.ensure(a))!;
    final drop = (await photos.ensure(b))!;
    final leftover = File('${keep.parent.path}/x.jpg.part')
      ..writeAsBytesSync([0]);

    await photos.prune([a]);

    expect(keep.existsSync(), isTrue);
    expect(drop.existsSync(), isFalse);
    expect(leftover.existsSync(), isFalse);
  });

  test(
    'file names are stable per URL, distinct across URLs, typed by extension',
    () {
      expect(HomePhotoStore.fileNameFor(a), HomePhotoStore.fileNameFor(a));
      expect(
        HomePhotoStore.fileNameFor(a),
        isNot(HomePhotoStore.fileNameFor(b)),
      );
      expect(HomePhotoStore.fileNameFor(b), endsWith('.webp'));
      expect(
        HomePhotoStore.fileNameFor(Uri.parse('https://x.example/photo')),
        endsWith('.img'),
      );
    },
  );
}
