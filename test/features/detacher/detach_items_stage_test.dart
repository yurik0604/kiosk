import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/detacher/data/detach_controller.dart';
import 'package:kiosk/src/features/detacher/domain/detacher.dart';
import 'package:kiosk/src/features/detacher/presentation/detach_items_stage.dart';
import 'package:kiosk/src/features/detacher/presentation/unpaid_tag_dialog.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

/// Detach state under the test's control.
class _FixedDetach extends DetachController {
  _FixedDetach(this._state);
  final DetachState _state;

  @override
  DetachState build() => _state;

  /// Push a new state, as a detacher poll would.
  void emit(DetachState next) => state = next;

  int finishCalls = 0;

  @override
  Future<void> finish() async => finishCalls++;
}

_FixedDetach? _controller;

Future<void> _pumpStage(
  WidgetTester tester,
  DetachState state, {
  Locale locale = const Locale('en'),
}) async {
  // A kiosk-sized screen, with the payment modal's 640 px content width.
  tester.view.physicalSize = const Size(1080, 1920);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        detachControllerProvider.overrideWith(
          () => _controller = _FixedDetach(state),
        ),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 576,
              child: SingleChildScrollView(child: DetachItemsStage()),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 1500));
}

DetachState _detaching({List<String> unexpected = const []}) => DetachState(
  phase: DetachPhase.detaching,
  items: const [
    DetachItem(epc: 'E1', status: DetachItemStatus.detached),
    DetachItem(epc: 'E2', status: DetachItemStatus.waiting),
    DetachItem(epc: 'E3', status: DetachItemStatus.failed, retries: 1),
    DetachItem(epc: 'E4', status: DetachItemStatus.notDetachable),
    DetachItem(epc: 'E5', status: DetachItemStatus.waiting),
    DetachItem(epc: 'E6', status: DetachItemStatus.waiting),
  ],
  unexpected: unexpected,
);

/// How visible the item list's scrollbar is (0 = hidden).
double scrollbarOpacity(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(Scrollbar),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
      ),
    ),
  );
  return (paint.foregroundPainter! as ScrollbarPainter)
      .fadeoutOpacityAnimation
      .value;
}

void main() {
  testWidgets('preparing: tells the shopper the detacher is getting ready', (
    tester,
  ) async {
    await _pumpStage(tester, const DetachState(phase: DetachPhase.preparing));
    expect(find.text('Getting the detacher ready'), findsOneWidget);
  });

  testWidgets('detaching: instructions, progress and only the hard tags', (
    tester,
  ) async {
    await _pumpStage(tester, _detaching());
    expect(find.text('Remove the security tags'), findsOneWidget);
    // 5 hard tags (E4 is not one), 1 released.
    expect(find.text('1'), findsOneWidget);
    expect(find.text(' / 5'), findsOneWidget);
    expect(find.text('tags removed'), findsNothing);
    expect(find.bySemanticsLabel('1 of 5 tags removed'), findsOneWidget);
    expect(find.text('E4'), findsNothing);
    expect(find.text('Removed'), findsOneWidget);
    expect(find.text('Place it again'), findsOneWidget);
    expect(find.text("I'm done"), findsOneWidget);
  });

  group('an unpaid item on the detacher', () {
    const message =
        "That item isn't on your receipt, so its tag can't be removed.";

    Future<void> placeUnpaid(WidgetTester tester, List<String> epcs) async {
      _controller!.emit(_detaching(unexpected: epcs));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('pops up once, and closes with its button', (tester) async {
      await _pumpStage(tester, _detaching());
      expect(find.byType(UnpaidTagDialog), findsNothing);

      await placeUnpaid(tester, const ['x9']);
      expect(find.byType(UnpaidTagDialog), findsOneWidget);
      expect(find.text("This item isn't paid for"), findsOneWidget);
      expect(find.text(message), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(UnpaidTagDialog), findsNothing);

      // The same tag reported again is not called out a second time…
      await placeUnpaid(tester, const ['X9']);
      expect(find.byType(UnpaidTagDialog), findsNothing);

      // …but another unpaid one is.
      await placeUnpaid(tester, const ['X9', 'Y7']);
      expect(find.byType(UnpaidTagDialog), findsOneWidget);
    });

    testWidgets('closes on its own when the detach step ends', (tester) async {
      await _pumpStage(tester, _detaching());
      await placeUnpaid(tester, const ['X9']);
      expect(find.byType(UnpaidTagDialog), findsOneWidget);

      _controller!.emit(
        _detaching(
          unexpected: const ['X9'],
        ).copyWith(phase: DetachPhase.finishing),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(UnpaidTagDialog), findsNothing);
      expect(find.text('Finishing up…'), findsOneWidget);
    });
  });

  testWidgets('finishing: the done button is disabled', (tester) async {
    await _pumpStage(
      tester,
      _detaching().copyWith(phase: DetachPhase.finishing),
    );
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    expect(find.text('Finishing up…'), findsOneWidget);
  });

  testWidgets('failed: retry and continue', (tester) async {
    await _pumpStage(
      tester,
      const DetachState(phase: DetachPhase.failed, error: 'down'),
    );
    expect(find.text("The detacher isn't responding"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('a longer list says how many items are below, until the end', (
    tester,
  ) async {
    await _pumpStage(tester, _detaching());
    // 5 hard tags: two cards show, the third peeks out.
    expect(find.text('3 more items'), findsOneWidget);

    await tester.tap(find.text('3 more items'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 more item'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('more item'), findsNothing);
  });

  testWidgets('scrolls to the item just detached when it is out of view', (
    tester,
  ) async {
    await _pumpStage(tester, _detaching());
    final list = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    double offset() =>
        tester.state<ScrollableState>(list.first).position.pixels;
    expect(offset(), 0);

    // E6, the last card, is below the fold when its tag releases.
    _controller!.emit(
      _detaching().copyWith(
        items: [
          for (final i in _detaching().items)
            i.epc == 'E6'
                ? const DetachItem(epc: 'E6', status: DetachItemStatus.detached)
                : i,
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    // Mid-scroll: the list is moving on its own, and no scrollbar shows.
    await tester.pump(const Duration(milliseconds: 120));
    expect(offset(), greaterThan(0));
    expect(scrollbarOpacity(tester), 0);
    await tester.pump(const Duration(seconds: 1));
    final position = tester.state<ScrollableState>(list.first).position;
    expect(offset(), position.maxScrollExtent);
    expect(find.text('E6').hitTestable(), findsOneWidget);
    expect(scrollbarOpacity(tester), 0);

    // The shopper's own scrolling still shows it.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(scrollbarOpacity(tester), greaterThan(0));
    await gesture.up();
    await tester.pump(const Duration(seconds: 3));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump(const Duration(seconds: 3));

    // A change already in view doesn't move the list.
    _controller!.emit(
      _controller!.state.copyWith(
        items: [
          for (final i in _controller!.state.items)
            i.epc == 'E5'
                ? const DetachItem(epc: 'E5', status: DetachItemStatus.detached)
                : i,
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(offset(), position.maxScrollExtent);
  });

  testWidgets('a short list shows every item, with no more-items cue', (
    tester,
  ) async {
    await _pumpStage(
      tester,
      const DetachState(
        phase: DetachPhase.detaching,
        items: [
          DetachItem(epc: 'E1', status: DetachItemStatus.waiting),
          DetachItem(epc: 'E2', status: DetachItemStatus.waiting),
          DetachItem(epc: 'E3', status: DetachItemStatus.waiting),
        ],
      ),
    );
    expect(find.text('E3'), findsOneWidget);
    expect(find.textContaining('more item'), findsNothing);
    expect(find.byType(Scrollbar), findsNothing);
  });

  group('no activity on the detach step', () {
    const stillThere = 'Are you still there?';

    testWidgets('asks "are you still there?" instead of ending at once', (
      tester,
    ) async {
      await _pumpStage(tester, _detaching());
      await tester.pump(const Duration(seconds: 61));
      expect(find.text(stillThere), findsOneWidget);
      expect(_controller!.finishCalls, 0);

      // The shopper answers: the step carries on, and the warning can come
      // back after another idle minute.
      await tester.tap(find.text('KEEP REMOVING TAGS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(stillThere), findsNothing);
      expect(_controller!.finishCalls, 0);
      await tester.pump(const Duration(seconds: 61));
      expect(find.text(stillThere), findsOneWidget);
    });

    testWidgets('left unanswered, it ends the step', (tester) async {
      await _pumpStage(tester, _detaching());
      await tester.pump(const Duration(seconds: 61));
      expect(find.text(stillThere), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(_controller!.finishCalls, 1);
    });

    testWidgets('a tag released on the detacher counts as activity', (
      tester,
    ) async {
      await _pumpStage(tester, _detaching());
      await tester.pump(const Duration(seconds: 45));
      _controller!.emit(
        _detaching().copyWith(
          items: const [
            DetachItem(epc: 'E1', status: DetachItemStatus.detached),
            DetachItem(epc: 'E2', status: DetachItemStatus.detached),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 45));
      expect(find.text(stillThere), findsNothing);
      await tester.pump(const Duration(seconds: 20));
      expect(find.text(stillThere), findsOneWidget);
    });
  });

  testWidgets('lays out right-to-left in Hebrew', (tester) async {
    await _pumpStage(tester, _detaching(), locale: const Locale('he'));
    expect(find.text('הסירו את תגי האבטחה'), findsOneWidget);
  });
}
