import 'package:flutter_test/flutter_test.dart';

import 'package:courtside_i_q/courtside_iq/app_lock/app_lock_policy.dart';

void main() {
  final t0 = DateTime(2026, 12, 19, 18);

  group('shouldRelock', () {
    test('off never locks', () {
      expect(
        shouldRelock(
            enabled: false,
            leftAt: t0,
            now: t0.add(const Duration(hours: 3))),
        isFalse,
      );
    });

    test('a short trip away does not lock', () {
      expect(
        shouldRelock(
            enabled: true,
            leftAt: t0,
            now: t0.add(const Duration(seconds: 30))),
        isFalse,
      );
    });

    test('a minute away locks', () {
      expect(
        shouldRelock(
            enabled: true, leftAt: t0, now: t0.add(const Duration(minutes: 1))),
        isTrue,
      );
    });

    test('never left: no lock', () {
      expect(shouldRelock(enabled: true, leftAt: null, now: t0), isFalse);
    });

    test('a clock moved backwards does not lock', () {
      expect(
        shouldRelock(
            enabled: true,
            leftAt: t0,
            now: t0.subtract(const Duration(minutes: 5))),
        isFalse,
      );
    });
  });

  group('copy matches the frames', () {
    test('iPhone', () {
      expect(AppLockCopy.body(ios: true),
          'Use Face ID to see your players and games.');
      expect(AppLockCopy.unlock(ios: true), 'Unlock with Face ID');
      expect(AppLockCopy.fallback(ios: true), 'Use passcode');
      expect(AppLockCopy.row(ios: true), 'Lock with Face ID');
    });

    test('Android', () {
      expect(AppLockCopy.body(ios: false),
          'Use your fingerprint to see your players and games.');
      expect(AppLockCopy.unlock(ios: false), 'Unlock with fingerprint');
      expect(AppLockCopy.fallback(ios: false), 'Use PIN');
      expect(AppLockCopy.row(ios: false), 'Lock with fingerprint');
    });

    test('no em dashes', () {
      for (final s in [
        AppLockCopy.title,
        AppLockCopy.reason,
        for (final ios in [true, false]) ...[
          AppLockCopy.body(ios: ios),
          AppLockCopy.unlock(ios: ios),
          AppLockCopy.fallback(ios: ios),
          AppLockCopy.row(ios: ios),
        ],
      ]) {
        expect(s.contains('\u2014'), isFalse, reason: s);
      }
    });
  });
}
