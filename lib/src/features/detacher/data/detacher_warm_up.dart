import 'dart:async';

import '../../../core/logging/app_logger.dart';
import '../domain/detacher.dart';

/// Prepare [detacher] at kiosk start, before the kiosk takes the reader:
/// - end a detach session a crash left open (it holds the reader, which then
///   refuses the kiosk);
/// - warm the detacher up ([Detacher.warmUp]), so its slow first-session
///   preparation happens now rather than in front of a shopper.
///
/// When the whole kiosk powers on, the app is up before the reader's detacher
/// service, so an unreachable detacher is retried every [retryDelay] until it
/// answers or [deadline] passes. [isCancelled] stops the retries early (e.g.
/// the kiosk's reader settings changed). Never throws.
Future<DetacherWarmUp> warmUpDetacher(
  Detacher detacher, {
  Duration deadline = const Duration(minutes: 2),
  Duration retryDelay = const Duration(seconds: 5),
  bool Function()? isCancelled,
}) async {
  final log = AppLogger.instance;
  final watch = Stopwatch()..start();
  // A reader that is still booting has no stale session to end.
  await detacher.abandon();
  var attempt = 0;
  while (true) {
    attempt++;
    final result = await detacher.warmUp();
    if (result != DetacherWarmUp.unreachable) return result;
    if (isCancelled?.call() ?? false) return result;
    if (watch.elapsed + retryDelay > deadline) {
      log.w(
        'Detacher: not reachable after ${watch.elapsed.inSeconds} s '
        '($attempt attempts) — the first sale will start it',
      );
      return result;
    }
    if (attempt == 1) {
      log.i(
        'Detacher: not reachable yet (reader still booting?) — retrying '
        'every ${retryDelay.inSeconds} s for up to ${deadline.inSeconds} s',
      );
    }
    await Future<void>.delayed(retryDelay);
    if (isCancelled?.call() ?? false) return DetacherWarmUp.unreachable;
  }
}
