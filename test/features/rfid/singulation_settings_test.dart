import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/rfid/domain/singulation_settings.dart';

void main() {
  group('SingulationSettings.fromJson', () {
    test('parses session + target + tag_population', () {
      final s = SingulationSettings.fromJson(const {
        'session': 2,
        'target': 'single',
        'tag_population': 40,
      });
      expect(s.session, 2);
      expect(s.target, SingulationTarget.single);
      expect(s.tagPopulation, 40);
    });

    test('clamps out-of-range session into 0..3', () {
      expect(SingulationSettings.fromJson(const {'session': 9}).session, 3);
      expect(SingulationSettings.fromJson(const {'session': -4}).session, 0);
    });

    test('defaults to S0 + dual when fields are absent', () {
      final s = SingulationSettings.fromJson(const {});
      expect(s.session, 0);
      expect(s.target, SingulationTarget.dual);
      expect(s.tagPopulation, isNull);
    });

    test('unknown target string falls back to dual', () {
      expect(
        SingulationSettings.fromJson(const {'target': 'bogus'}).target,
        SingulationTarget.dual,
      );
    });
  });

  group('SingulationSettings serialization', () {
    test('toJson uses snake_case and omits null tag population', () {
      const s = SingulationSettings(session: 1, target: SingulationTarget.dual);
      expect(s.toJson(), {'session': 1, 'target': 'dual'});
    });

    test('toChannelMap uses camelCase keys matching the Kotlin parser', () {
      const s = SingulationSettings(
        session: 3,
        target: SingulationTarget.single,
        tagPopulation: 16,
      );
      expect(s.toChannelMap(), {
        'session': 3,
        'target': 'single',
        'tagPopulation': 16,
      });
    });

    test('round-trips through toJson', () {
      const s = SingulationSettings(
        session: 2,
        target: SingulationTarget.single,
        tagPopulation: 25,
      );
      expect(SingulationSettings.fromJson(s.toJson()).session, s.session);
      expect(SingulationSettings.fromJson(s.toJson()).target, s.target);
      // tag_population survives the JSON round-trip.
      expect(SingulationSettings.fromJson(s.toJson()).tagPopulation, 25);
    });
  });

  test('cartDefault is S0 + dual', () {
    expect(SingulationSettings.cartDefault.session, 0);
    expect(SingulationSettings.cartDefault.target, SingulationTarget.dual);
  });
}
