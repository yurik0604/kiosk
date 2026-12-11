import 'package:flutter/foundation.dart';

/// The photos the home screen's attract panel fades through
/// (`effective_home_slides`): the group's (`pos_settings.home_slides`), or the
/// kiosk's own when its `catalog_config.home_slides` overrides them.
///
/// ```json
/// "effective_home_slides": {
///   "enabled": true,
///   "items": [{"image_url": "https://images.guyde.org/acme/main/home/3f2a.jpg"}],
///   "source": "group"
/// }
/// ```
///
/// Read leniently: an entry that isn't an http(s) URL is skipped, and a
/// backend that predates the setting (no `effective_home_slides`) reads as
/// [none] — the app's default photos.
@immutable
class KioskHomeSlides {
  const KioskHomeSlides({this.enabled = false, this.items = const []});

  /// No photos of its own: the home screen shows the app's default photos.
  static const none = KioskHomeSlides();

  /// Whether the photos are switched on.
  final bool enabled;

  /// The photos' URLs, in display order.
  final List<Uri> items;

  /// The photos the home screen shows: [items] while [enabled], else none.
  List<Uri> get shown => enabled ? items : const [];

  factory KioskHomeSlides.fromJson(Map<dynamic, dynamic> json) {
    final raw = json['items'];
    final items = <Uri>[
      if (raw is List)
        for (final item in raw)
          if (item is Map) ?_photoUrl(item['image_url']),
    ];
    return KioskHomeSlides(enabled: json['enabled'] == true, items: items);
  }

  static Uri? _photoUrl(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value.trim());
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return null;
    }
    return uri.host.isEmpty ? null : uri;
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'items': [
      for (final url in items) {'image_url': url.toString()},
    ],
  };

  @override
  bool operator ==(Object other) =>
      other is KioskHomeSlides &&
      other.enabled == enabled &&
      listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(enabled, Object.hashAll(items));
}
