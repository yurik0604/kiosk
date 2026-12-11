import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The photos the home screen's attract panel cycles through, in order.
///
/// Demo placeholders for now: the store's own photos, uploaded in the
/// dashboard and kept on the kiosk for offline use, replace this list in the
/// next step. An empty list (or photos that can't load, e.g. offline) shows the
/// calm store-name panel instead.
final homeSlidesProvider = Provider<List<Uri>>(
  (ref) => [
    Uri.parse(
      'https://images.unsplash.com/photo-1483985988355-763728e1935b?w=1600&q=80',
    ),
    Uri.parse(
      'https://images.unsplash.com/photo-1556905055-8f358a7a47b2?w=1600&q=80',
    ),
    Uri.parse(
      'https://images.unsplash.com/photo-1490481651871-ab68de25d43d?w=1600&q=80',
    ),
  ],
);
