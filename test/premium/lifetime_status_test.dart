// LF17 PR 4: who sees "You're set for life" and the Today cancel reminder.

import 'package:flutter_test/flutter_test.dart';

import 'package:courtside_i_q/features/premium/lifetime_status.dart';

final _renewing = RenewingPlan(
  productId: 'monthly',
  price: r'$5.99',
  renewsAt: DateTime(2027, 1, 12, 12),
);

LifetimeFacts _facts({
  bool premium = true,
  bool subscribed = true,
  RenewingPlan? renewing,
}) => LifetimeFacts(
  premium: premium,
  everSubscribed: subscribed,
  renewing: renewing,
);

void main() {
  test('the dev override is never committed set', () {
    expect(
      kDebugForceLifetimeFacts,
      isNull,
      reason: 'Set it back to null before committing.',
    );
  });

  group('You’re set for life', () {
    test('iPhone: a past subscriber sees it once, plan still renewing', () {
      final f = _facts(renewing: _renewing);
      expect(shouldShowSetForLife(f, isIos: true, alreadySeen: false), isTrue);
      expect(shouldShowSetForLife(f, isIos: true, alreadySeen: true), isFalse);
    });

    test('Android waits until the plan really won’t renew', () {
      expect(
        shouldShowSetForLife(
          _facts(renewing: _renewing),
          isIos: false,
          alreadySeen: false,
        ),
        isFalse,
      );
      expect(
        shouldShowSetForLife(_facts(), isIos: false, alreadySeen: false),
        isTrue,
      );
    });

    test('never for a parent who never subscribed', () {
      expect(
        shouldShowSetForLife(
          _facts(subscribed: false),
          isIos: true,
          alreadySeen: false,
        ),
        isFalse,
      );
    });

    test('never before the lifetime grant makes them premium', () {
      expect(
        shouldShowSetForLife(
          _facts(premium: false),
          isIos: true,
          alreadySeen: false,
        ),
        isFalse,
      );
    });
  });

  group('Today cancel reminder', () {
    test('iPhone, while the old plan will renew', () {
      expect(
        shouldShowCancelReminder(_facts(renewing: _renewing), isIos: true),
        isTrue,
      );
    });
    test('goes away once cancelled', () {
      expect(shouldShowCancelReminder(_facts(), isIos: true), isFalse);
    });
    test('never on Android (we cancel those ourselves)', () {
      expect(
        shouldShowCancelReminder(_facts(renewing: _renewing), isIos: false),
        isFalse,
      );
    });
  });

  group('copy', () {
    test('uses the real date and price', () {
      expect(
        setForLifeCancelLine(_renewing),
        "Apple doesn't let us cancel it for you. Cancel by Jan 12 or "
        "you'll be charged \$5.99 again. You keep everything either way.",
      );
      expect(
        cancelReminderLine(_renewing),
        "Courtside IQ is yours for life. Cancel by Jan 12 so you aren't "
        'charged again.',
      );
    });

    test('never invents a date or price the store didn’t give', () {
      const bare = RenewingPlan(productId: 'monthly');
      expect(
        setForLifeCancelLine(bare),
        "Apple doesn't let us cancel it for you. Cancel it or you'll be "
        'charged again. You keep everything either way.',
      );
      expect(
        cancelReminderLine(bare),
        "Courtside IQ is yours for life. Cancel it so you aren't charged "
        'again.',
      );
    });

    test('no em dashes anywhere', () {
      for (final s in [
        setForLifeCancelLine(_renewing),
        setForLifeCancelLine(null),
        cancelReminderLine(_renewing),
      ]) {
        expect(s.contains('—'), isFalse);
      }
    });
  });
}
