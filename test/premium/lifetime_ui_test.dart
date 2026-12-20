// LF17 PR 4: the lifetime paywall, "You're set for life", the Today cancel
// banner and Menu's Restore purchases, against the approved frames.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:courtside_i_q/courtside_iq/design/ci_theme.dart';
import 'package:courtside_i_q/features/home/widgets/today_promo_banner.dart';
import 'package:courtside_i_q/features/premium/lifetime_status.dart';
import 'package:courtside_i_q/features/premium/paywall_page.dart';
import 'package:courtside_i_q/features/premium/paywall_repository.dart';
import 'package:courtside_i_q/features/premium/set_for_life_page.dart';

class _Repo implements PaywallRepository {
  _Repo({this.offer = const PaywallOffer()});
  final PaywallOffer offer;
  final purchased = <String>[];

  @override
  Future<PaywallOffer> loadOffer() async => offer;
  @override
  Future<bool> isPremium() async => false;
  @override
  Future<PurchaseOutcome> purchase(String packageId) async {
    purchased.add(packageId);
    return PurchaseOutcome.cancelled;
  }

  @override
  Future<PurchaseOutcome> restore() async => PurchaseOutcome.failed;
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(MaterialApp(theme: CiTheme.base(), home: child));
  await tester.pumpAndSettle();
}

void main() {
  group('lifetime paywall (1390:6687)', () {
    testWidgets('one Lifetime row at the store price, no subscriptions', (
      tester,
    ) async {
      final repo = _Repo(
        offer: const PaywallOffer(
          lifetime: PaywallPlan(
            packageId: 'lifetime',
            price: r'$24.99',
            hasTrial: false,
          ),
        ),
      );
      await _pump(tester, PaywallPage(repository: repo, localFirst: true));
      expect(find.text('Lifetime'), findsOneWidget);
      expect(find.text('Pay once, keep it for life'), findsOneWidget);
      expect(find.text(r'$24.99'), findsOneWidget);
      expect(find.text('one time'), findsOneWidget);
      expect(find.text('Unlock for life'), findsOneWidget);
      expect(
        find.text('One-time purchase. No subscription, nothing to cancel.'),
        findsOneWidget,
      );
      expect(find.text('Monthly'), findsNothing);
      expect(find.text('Weekly'), findsNothing);
      expect(find.text('Start free trial'), findsNothing);

      await tester.tap(find.text('Unlock for life'));
      await tester.pumpAndSettle();
      expect(repo.purchased, ['lifetime']);
    });

    testWidgets('before the store answers: fallback price, and a tap says '
        'it did not go through instead of charging nothing silently', (
      tester,
    ) async {
      final repo = _Repo();
      await _pump(tester, PaywallPage(repository: repo, localFirst: true));
      expect(find.text(r'$24.99'), findsOneWidget);
      await tester.tap(find.text('Unlock for life'));
      await tester.pumpAndSettle();
      expect(repo.purchased, isEmpty);
      expect(find.text('Unlock for life'), findsNothing);
    });
  });

  group('You’re set for life', () {
    final renewing = RenewingPlan(
      productId: 'monthly',
      price: r'$5.99',
      renewsAt: DateTime(2027, 1, 12, 12),
    );

    testWidgets('iPhone: date, price and both buttons (1390:6796)', (
      tester,
    ) async {
      var opened = 0;
      await _pump(
        tester,
        SetForLifePage(
          isIos: true,
          renewing: renewing,
          onManage: () async => opened++,
        ),
      );
      expect(find.text('THANK YOU'), findsOneWidget);
      expect(find.text('You’re set for life'), findsOneWidget);
      expect(
        find.text('One step left: cancel your subscription'),
        findsOneWidget,
      );
      expect(find.textContaining('Cancel by Jan 12'), findsOneWidget);
      expect(find.textContaining(r'$5.99'), findsOneWidget);
      expect(find.text('I’ll do it later'), findsOneWidget);
      await tester.tap(find.text('Open subscription settings'));
      await tester.pumpAndSettle();
      expect(opened, 1);
    });

    testWidgets('Android: cancelled line and Got it (1390:6844)', (
      tester,
    ) async {
      await _pump(tester, const SetForLifePage(isIos: false));
      expect(
        find.text(
          'We’ve cancelled your subscription, so you won’t be '
          'charged again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Open subscription settings'), findsNothing);
    });
  });

  testWidgets('Today cancel banner (1393:6728)', (tester) async {
    var taps = 0;
    await _pump(
      tester,
      Scaffold(
        body: TodayPromoBanner(
          purpose: TodayPromoPurpose.cancelOld,
          detail:
              "Courtside IQ is yours for life. Cancel by Jan 12 so you "
              "aren't charged again.",
          onTap: () => taps++,
        ),
      ),
    );
    expect(find.text('Cancel your old subscription'), findsOneWidget);
    expect(find.textContaining('Cancel by Jan 12'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(taps, 1);
  });
}
