import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/config/app_version.dart';

void main() {
  test('full is the pubspec form, name+build', () {
    const v = AppVersion(name: '1.4.0', buildNumber: '12');
    expect(v.full, '1.4.0+12');
    expect('$v', '1.4.0+12');
  });

  test('a missing build number leaves just the name', () {
    expect(const AppVersion(name: '1.4.0', buildNumber: '').full, '1.4.0');
  });
}
