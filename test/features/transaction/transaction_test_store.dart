import 'dart:io';

import 'package:kiosk/objectbox.g.dart';
import 'package:kiosk/src/core/database/object_box.dart';

/// Opens an [ObjectBox] backed by a fresh temp directory for a test, and
/// returns it alongside a dispose callback that closes the store and deletes
/// the directory. Vary [suffix] per test so parallel tests don't share a store.
Future<({ObjectBox box, void Function() dispose})> openTestObjectBox(
  String suffix,
) async {
  final dir = Directory.systemTemp.createTempSync('kiosk_txn_test_$suffix');
  final store = await openStore(directory: dir.path);
  final box = ObjectBox.forTesting(store);
  return (
    box: box,
    dispose: () {
      store.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    },
  );
}
