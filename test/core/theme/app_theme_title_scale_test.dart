import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/theme/app_theme.dart';

void main() {
  group('AppTheme.titleScaleFor', () {
    test('keeps full-size titles on a large display', () {
      expect(AppTheme.titleScaleFor(const Size(1280, 2048)), 1.0);
      expect(AppTheme.titleScaleFor(const Size(1440, 2560)), 1.0);
    });

    test('shrinks titles on a compact 10" tablet (800×1280)', () {
      expect(
        AppTheme.titleScaleFor(const Size(800, 1280)),
        closeTo(800 / 1280, 1e-9),
      );
    });

    test('uses the shortest side, so rotation does not change it', () {
      expect(
        AppTheme.titleScaleFor(const Size(1280, 800)),
        AppTheme.titleScaleFor(const Size(800, 1280)),
      );
    });

    test('never shrinks below the readable floor', () {
      expect(AppTheme.titleScaleFor(const Size(360, 640)), 0.55);
    });
  });
}
