import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/device_info/data/device_info_service.dart';
import 'package:kiosk/src/features/device_info/domain/device_info.dart';
import 'package:kiosk/src/features/device_info/presentation/device_info_sheet.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

/// What the P50Ai tablet reports: Vulkan present, yet Flutter runs OpenGL ES.
const _p50Map = <String, Object?>{
  'manufacturer': 'Blackview',
  'model': 'P50Ai_ROW',
  'androidRelease': '15',
  'sdkInt': 35,
  'gpu': 'PowerVR B-Series BXM-4-64',
  'activeBackend': 'OpenGLES',
  'vulkanVersion': '1.3.0',
  'glesVersion': '3.2',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RenderingEngine.tryParse', () {
    test('reads the engine log names', () {
      expect(RenderingEngine.tryParse('Vulkan'), RenderingEngine.vulkan);
      expect(RenderingEngine.tryParse('OpenGLES'), RenderingEngine.openGles);
      expect(RenderingEngine.tryParse(null), isNull);
      expect(RenderingEngine.tryParse(''), isNull);
      expect(RenderingEngine.tryParse('Metal'), isNull);
    });
  });

  group('DeviceInfo', () {
    test('parses the platform map', () {
      final info = DeviceInfo.fromMap(_p50Map);
      expect(info.selectedEngine, RenderingEngine.openGles);
      expect(info.supportedEngines, [
        RenderingEngine.vulkan,
        RenderingEngine.openGles,
      ]);
      expect(info.deviceName, 'Blackview P50Ai_ROW');
    });

    test('flags a rejected Vulkan driver only when Vulkan exists', () {
      expect(DeviceInfo.fromMap(_p50Map).vulkanDriverRejected, isTrue);
      expect(
        DeviceInfo.fromMap({
          ..._p50Map,
          'activeBackend': 'Vulkan',
        }).vulkanDriverRejected,
        isFalse,
      );
      expect(
        DeviceInfo.fromMap({
          ..._p50Map,
          'vulkanVersion': null,
        }).vulkanDriverRejected,
        isFalse,
      );
    });

    test('does not repeat a manufacturer the model starts with', () {
      expect(
        const DeviceInfo(
          manufacturer: 'Samsung',
          model: 'SAMSUNG SM-X200',
        ).deviceName,
        'SAMSUNG SM-X200',
      );
      expect(const DeviceInfo().deviceName, isNull);
    });
  });

  group('DeviceInfoService', () {
    const channel = MethodChannel('test/device_info');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reads the info on Android', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getInfo');
        return _p50Map;
      });
      final service = DeviceInfoService(
        channel: channel,
        platform: TargetPlatform.android,
      );
      final info = await service.getInfo();
      expect(info?.gpu, 'PowerVR B-Series BXM-4-64');
    });

    test('is null off Android, without calling the platform', () async {
      var called = false;
      messenger.setMockMethodCallHandler(channel, (_) async {
        called = true;
        return _p50Map;
      });
      final service = DeviceInfoService(
        channel: channel,
        platform: TargetPlatform.iOS,
      );
      expect(await service.getInfo(), isNull);
      expect(called, isFalse);
    });

    test('is null when the platform side fails', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'boom'),
      );
      final service = DeviceInfoService(
        channel: channel,
        platform: TargetPlatform.android,
      );
      expect(await service.getInfo(), isNull);
    });
  });

  testWidgets('panel shows the selected engine, support and the note', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWith(
            (ref) async => DeviceInfo.fromMap(_p50Map),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DeviceInfoSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Device info'), findsOneWidget);
    expect(find.text('PowerVR B-Series BXM-4-64'), findsOneWidget);
    expect(find.text('OpenGL ES · automatic'), findsOneWidget);
    expect(find.text('Supported · 1.3.0'), findsOneWidget); // Vulkan
    expect(find.text('Supported · 3.2'), findsOneWidget); // OpenGL ES
    expect(find.text('15 (API 35)'), findsOneWidget);
    expect(find.text('800 × 1280 px · 160 dpi'), findsOneWidget);
    // Flutter only goes by the on/off switch (the 0.5× speed doesn't apply).
    expect(find.text('On'), findsOneWidget);
    expect(
      find.textContaining("didn't accept this GPU's Vulkan driver"),
      findsOneWidget,
    );
  });

  testWidgets('panel shows Unknown when the info is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [deviceInfoProvider.overrideWith((ref) async => null)],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DeviceInfoSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unknown'), findsWidgets);
    expect(find.textContaining('Vulkan driver'), findsNothing);
  });
}
