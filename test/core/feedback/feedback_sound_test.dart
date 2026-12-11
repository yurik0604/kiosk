import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/feedback/feedback_sound.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('kiosk/feedback_sound');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late DateTime now;

  setUp(() {
    calls = [];
    now = DateTime(2026, 12, 11, 12);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  FeedbackSound sound({TargetPlatform platform = TargetPlatform.android}) =>
      FeedbackSound(platform: platform, clock: () => now);

  test('items added together share one beep', () async {
    final s = sound();
    s.itemAdded();
    now = now.add(const Duration(milliseconds: 40));
    s.itemAdded();
    now = now.add(const Duration(milliseconds: 40));
    s.itemAdded();
    await pumpEventQueue();
    expect(calls, ['itemAdded']);
  });

  test('items added further apart each beep', () async {
    final s = sound();
    s.itemAdded();
    now = now.add(FeedbackSound.itemAddedGap);
    s.itemAdded();
    await pumpEventQueue();
    expect(calls, ['itemAdded', 'itemAdded']);
  });

  test('error plays the error tone, never throttled', () async {
    final s = sound();
    s.itemAdded();
    s.error();
    s.error();
    await pumpEventQueue();
    expect(calls, ['itemAdded', 'error', 'error']);
  });

  test('silent off Android', () async {
    sound(platform: TargetPlatform.iOS)
      ..itemAdded()
      ..error();
    await pumpEventQueue();
    expect(calls, isEmpty);
  });

  test('a missing platform side is ignored', () async {
    messenger.setMockMethodCallHandler(channel, null);
    sound()
      ..itemAdded()
      ..error();
    await pumpEventQueue();
  });
}
