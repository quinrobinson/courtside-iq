// Fuller insights PR 2: the Menu row, the download sheet, the Wi-Fi and
// Remove confirms, the end-of-download notices, and the paywall's insights
// slide. Frames: Local-first (2.2) › 5 · Fuller insights (1425:2093).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:courtside_i_q/backend/ondevice_ai/fuller_insights_service.dart';
import 'package:courtside_i_q/courtside_iq/design/ci_theme.dart';
import 'package:courtside_i_q/courtside_iq/insights/fuller_insights.dart';
import 'package:courtside_i_q/features/app_lock/app_lock_gate.dart';
import 'package:courtside_i_q/features/home/entitlement_status.dart';
import 'package:courtside_i_q/features/insights/fuller_insights_flows.dart';
import 'package:courtside_i_q/features/menu/account_repository.dart';
import 'package:courtside_i_q/features/menu/menu_page.dart';
import 'package:courtside_i_q/features/premium/paywall_content.dart';

import 'fake_phone.dart';

Future<bool> _no() async => false;
Future<bool> _yes() async => true;
Future<void> _ignore(bool _) async {}

class _LockOff extends AppLockActions {
  const _LockOff()
      : super(isOn: _no, setOn: _ignore, canLock: _yes, unlock: _yes);
}

class _NoAccount implements AccountRepository {
  @override
  Future<AccountProfile> load() async => const AccountProfile();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Harness {
  final phone = FakePhone();
  late final service = FullerInsightsService(phone, dev: false);
  int paywalls = 0;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  EntitlementStatus status = EntitlementStatus.premium,
  bool offered = true,
  _Harness? harness,
}) async {
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final h = harness ?? _Harness();
  await tester.pumpWidget(
    MaterialApp(
      theme: CiTheme.base(),
      home: MenuPage(
        localFirst: true,
        repository: _NoAccount(),
        entitlementReader: () async => status,
        versionReader: () async => 'v2.2.0',
        lastBackupReader: () async => null,
        restorePurchases: () async => false,
        appLock: const _LockOff(),
        isIos: true,
        fullerInsights: h.service,
        fullerInsightsOffered: () async => offered,
        openFullerInsightsPaywall: (_) async => h.paywalls++,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return h;
}

void main() {
  testWidgets('hidden on a phone that is not offered the download',
      (tester) async {
    await _pump(tester, offered: false);
    expect(find.text('INSIGHTS'), findsNothing);
    expect(find.text('Fuller insights'), findsNothing);
  });

  testWidgets('a Premium parent sees Off, and Download starts it on Wi-Fi',
      (tester) async {
    final h = await _pump(tester);
    expect(find.text('INSIGHTS'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);

    await tester.tap(find.text('Fuller insights'));
    await tester.pumpAndSettle();
    for (final t in const [
      FullerInsightsCopy.sheetTitle,
      FullerInsightsCopy.sheetSub,
      FullerInsightsCopy.privateTitle,
      FullerInsightsCopy.sizeTitle,
      FullerInsightsCopy.notNow,
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.tap(find.text(FullerInsightsCopy.download));
    await tester.pumpAndSettle();

    expect(h.phone.downloads, 1);
    h.phone.progress!(0.429);
    await tester.pump();
    expect(find.text('Downloading 42%'), findsOneWidget);
    h.phone.finish();
    await tester.pumpAndSettle();
    expect(find.text('On'), findsOneWidget);
  });

  testWidgets('Not now leaves it off', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Fuller insights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FullerInsightsCopy.notNow));
    await tester.pumpAndSettle();
    expect(h.phone.downloads, 0);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('on mobile data it asks first; Wait for Wi-Fi downloads nothing',
      (tester) async {
    final h = _Harness()..phone.wifi = false;
    await _pump(tester, harness: h);
    await tester.tap(find.text('Fuller insights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FullerInsightsCopy.download));
    await tester.pumpAndSettle();
    expect(find.text(FullerInsightsCopy.wifiTitle), findsOneWidget);
    expect(find.text(FullerInsightsCopy.wifiBody), findsOneWidget);
    await tester.tap(find.text(FullerInsightsCopy.wifiCancel));
    await tester.pumpAndSettle();
    expect(h.phone.downloads, 0);
  });

  testWidgets('Download anyway starts it on mobile data', (tester) async {
    final h = _Harness()..phone.wifi = false;
    await _pump(tester, harness: h);
    await tester.tap(find.text('Fuller insights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FullerInsightsCopy.download));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FullerInsightsCopy.wifiConfirm));
    await tester.pumpAndSettle();
    expect(h.phone.downloads, 1);
  });

  testWidgets('On: Remove asks, then frees the space', (tester) async {
    final h = _Harness();
    final started = h.service.start();
    await tester.pump();
    h.phone.finish();
    await started;
    await _pump(tester, harness: h);
    expect(find.text('On'), findsOneWidget);

    await tester.tap(find.text('Fuller insights'));
    await tester.pumpAndSettle();
    expect(find.text(FullerInsightsCopy.removeTitle), findsOneWidget);
    expect(find.text(FullerInsightsCopy.removeBody), findsOneWidget);
    await tester.tap(find.text(FullerInsightsCopy.removeConfirm));
    await tester.pumpAndSettle();
    expect(h.phone.files, isEmpty);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('a Free parent sees Premium and the tap opens the paywall',
      (tester) async {
    final h = await _pump(tester, status: EntitlementStatus.never);
    // The plan row's label, and this row's value (the group label is caps).
    expect(find.text('Premium'), findsNWidgets(2));
    expect(find.text('Free'), findsOneWidget);
    await tester.tap(find.text('Fuller insights'));
    await tester.pumpAndSettle();
    expect(h.paywalls, 1);
    expect(h.phone.downloads, 0);
  });

  testWidgets('a download ending shows Ready, or Couldn\'t finish, once',
      (tester) async {
    final key = GlobalKey<NavigatorState>();
    final h = _Harness();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        theme: CiTheme.base(),
        home: const Scaffold(),
      ),
    );
    final notices = FullerInsightsNotices(h.service, key);
    addTearDown(notices.dispose);

    // Fails: kept, so it can resume.
    final first = h.service.start();
    await tester.pump();
    h.phone.pending!.completeError(Exception('connection lost'));
    await first;
    await tester.pumpAndSettle();
    expect(find.text(FullerInsightsCopy.failedTitle), findsOneWidget);
    expect(find.text(FullerInsightsCopy.failedBody), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(h.service.state, FullerInsightsState.paused);

    // Finishes.
    final second = h.service.start();
    await tester.pump();
    h.phone.finish();
    await second;
    await tester.pumpAndSettle();
    expect(find.text(FullerInsightsCopy.readyTitle), findsOneWidget);
    expect(find.text(FullerInsightsCopy.readyBody), findsOneWidget);
  });

  test('the insights slide changes only its body, and only from the row', () {
    final plain = paywallSlidesFor(fullerInsights: false);
    final fuller = paywallSlidesFor(fullerInsights: true);
    expect(plain.map((s) => s.body), kPaywallSlides.map((s) => s.body));
    for (var i = 0; i < fuller.length; i++) {
      expect(fuller[i].headline, kPaywallSlides[i].headline);
      expect(fuller[i].label, kPaywallSlides[i].label);
      expect(
        fuller[i].body,
        i == kFullerInsightsSlideIndex
            ? kFullerInsightsSlideBody
            : kPaywallSlides[i].body,
      );
    }
    expect(kPaywallSlides[kFullerInsightsSlideIndex].headline,
        'Every game, decoded');
  });

  group('After-game offer (PR 3)', () {
    test('due only once, for Premium on a capable phone, never with the '
        'backup reminder', () {
      bool due({
        bool premium = true,
        bool offered = true,
        FullerInsightsState state = FullerInsightsState.off,
        bool shown = false,
        bool backup = false,
      }) =>
          fullerInsightsOfferDue(
            premium: premium,
            offered: offered,
            state: state,
            alreadyShown: shown,
            backupReminderDue: backup,
          );
      expect(due(), isTrue);
      expect(due(premium: false), isFalse);
      expect(due(offered: false), isFalse);
      expect(due(state: FullerInsightsState.on), isFalse);
      expect(due(state: FullerInsightsState.paused), isFalse);
      expect(due(shown: true), isFalse);
      expect(due(backup: true), isFalse);
    });

    Future<FullerInsightsService> pumpOffer(
      WidgetTester tester, {
      required FakePhone phone,
      bool premium = true,
      bool backupDue = false,
    }) async {
      final service = FullerInsightsService(phone, dev: false);
      await tester.pumpWidget(
        MaterialApp(
          theme: CiTheme.base(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => maybeShowFullerInsightsOffer(
                  context,
                  service: service,
                  facts: FullerInsightsOfferFacts(
                    premium: () async => premium,
                    offered: () async => true,
                    backupReminderDue: () async => backupDue,
                  ),
                ),
                child: const Text('saved'),
              ),
            ),
          ),
        ),
      );
      return service;
    }

    testWidgets('shows the sheet once; Not now never brings it back',
        (tester) async {
      final phone = FakePhone();
      await pumpOffer(tester, phone: phone);
      await tester.tap(find.text('saved'));
      await tester.pumpAndSettle();
      expect(find.text(FullerInsightsCopy.sheetTitle), findsOneWidget);
      await tester.tap(find.text(FullerInsightsCopy.notNow));
      await tester.pumpAndSettle();
      expect(phone.downloads, 0);

      await tester.tap(find.text('saved'));
      await tester.pumpAndSettle();
      expect(find.text(FullerInsightsCopy.sheetTitle), findsNothing);
    });

    testWidgets('Download from the offer starts the download', (tester) async {
      final phone = FakePhone();
      await pumpOffer(tester, phone: phone);
      await tester.tap(find.text('saved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(FullerInsightsCopy.download));
      await tester.pumpAndSettle();
      expect(phone.downloads, 1);
    });

    testWidgets('waits when the backup reminder is due, and for a Free parent',
        (tester) async {
      final phone = FakePhone();
      await pumpOffer(tester, phone: phone, backupDue: true);
      await tester.tap(find.text('saved'));
      await tester.pumpAndSettle();
      expect(find.text(FullerInsightsCopy.sheetTitle), findsNothing);
      // Not used up: it can still show on a later save.
      expect(phone.store['fuller_insights_offer_shown'], isNull);

      await pumpOffer(tester, phone: phone, premium: false);
      await tester.tap(find.text('saved'));
      await tester.pumpAndSettle();
      expect(find.text(FullerInsightsCopy.sheetTitle), findsNothing);
    });
  });
}

