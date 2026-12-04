import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/admin/presentation/kiosk_menu_screen.dart';
import 'package:kiosk/src/features/auth/data/auth_controller.dart';
import 'package:kiosk/src/features/auth/domain/auth_state.dart';
import 'package:kiosk/src/features/auth/domain/auth_user.dart';
import 'package:kiosk/src/features/kiosk/data/kiosk_controller.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_group_ref.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_location.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_state.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

class _FakeKioskController extends KioskController {
  _FakeKioskController(this._kiosk);

  final Kiosk _kiosk;

  @override
  KioskStateData build() => KioskStateData.ready(_kiosk);
}

class _FakeAuthController extends AuthController {
  @override
  AuthStateData build() => const AuthStateData.authenticated(
    AuthUser(id: 1, username: 'staff', email: 's@x', fullName: 'Dana Levi'),
  );
}

Kiosk _kiosk({KioskLocation? location}) => Kiosk(
  id: 3,
  name: 'Front Kiosk',
  slug: 'front-kiosk',
  description: 'Front-entrance self-checkout kiosk',
  location: location,
  group: const KioskGroupRef(id: 7, name: 'Retail West', slug: 'retail-west'),
  accessCode: '5555',
  catalogConfig: const {},
  rfidConfig: KioskRfidConfig.fromJson(const {}),
);

Future<void> _pump(
  WidgetTester tester,
  Kiosk kiosk, {
  Locale locale = const Locale('en'),
  Size size = const Size(800, 1280),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        kioskControllerProvider.overrideWith(() => _FakeKioskController(kiosk)),
        authControllerProvider.overrideWith(_FakeAuthController.new),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const KioskMenuScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the kiosk as the big title with its location and info', (
    tester,
  ) async {
    await _pump(
      tester,
      _kiosk(
        location: const KioskLocation(
          id: 5,
          name: 'Downtown Store',
          label: 'DT-01',
        ),
      ),
    );

    // The staff screens' header: a back button and the menu's title.
    expect(find.text('Kiosk Menu'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.text('Front Kiosk'), findsOneWidget);
    expect(find.text('Downtown Store · DT-01'), findsOneWidget);
    expect(find.text('Front-entrance self-checkout kiosk'), findsOneWidget);
    expect(find.text('Retail West'), findsOneWidget);
    expect(find.text('retail-west'), findsOneWidget);
    expect(find.text('#3'), findsOneWidget);
    expect(find.text('front-kiosk'), findsOneWidget);
    expect(find.text('Dana Levi'), findsOneWidget);
    expect(find.text('staff'), findsOneWidget);
    expect(find.text('DL'), findsOneWidget);
  });

  testWidgets('stacks the identity panel on a narrow screen', (tester) async {
    await _pump(tester, _kiosk(), size: const Size(480, 1280));
    expect(tester.takeException(), isNull);
    final group = tester.getTopLeft(find.text('Retail West'));
    final id = tester.getTopLeft(find.text('#3'));
    final user = tester.getTopLeft(find.text('Dana Levi'));
    expect(id.dy, greaterThan(group.dy));
    expect(user.dy, greaterThan(id.dy));
  });

  testWidgets('lists every menu destination and sign-out', (tester) async {
    await _pump(tester, _kiosk());

    for (final label in [
      'Catalog',
      'Transactions',
      'Restore tags',
      'Deactivate tags',
      'Reader Settings',
      'Printer Setup',
      'Preferences',
      'Device info',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.scrollUntilVisible(find.text('Sign out'), 200);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('says when no location is assigned', (tester) async {
    await _pump(tester, _kiosk());
    expect(find.text('No location assigned'), findsOneWidget);
  });

  testWidgets('lays out in Hebrew (RTL) without overflow', (tester) async {
    await _pump(tester, _kiosk(), locale: const Locale('he'));
    expect(tester.takeException(), isNull);
    expect(find.text('תפעול'.toUpperCase()), findsOneWidget);
  });
}
