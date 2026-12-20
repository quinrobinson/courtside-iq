// App lock - local-first LF17 (PR 5)
//
// When the app asks for Face ID or a fingerprint, and the words it uses.
// Pure Dart so the timing rules are tested without a phone.
//
// Figma: "App lock · Face ID (local-first)" 1393:6680 and
// "App lock · Fingerprint (Android, local-first)" 1430:2544 on the
// Local-first (2.2) page; the Menu row in 1390:6513 / 1430:2494.
//
// THE LOCK IS OFF BY DEFAULT. A parent turns it on in Menu > PRIVACY, and
// turning it on asks for Face ID or a fingerprint once, so nobody locks
// themselves out with a phone that cannot unlock.

/// How long the app may sit in the background before it locks again.
/// Approved with the drafts (2026-12-19): a quick trip to Messages does not
/// make a parent unlock twice, but a phone left on the bleachers does.
const Duration kAppLockGrace = Duration(minutes: 1);

/// Whether coming back to the app should show the lock screen.
///
/// [leftAt] is when the app went to the background, or null when it never
/// did (or the time was cleared after an unlock).
bool shouldRelock({
  required bool enabled,
  required DateTime? leftAt,
  required DateTime now,
  Duration grace = kAppLockGrace,
}) => enabled && leftAt != null && !now.difference(leftAt).isNegative &&
    now.difference(leftAt) >= grace;

/// The words on the lock screen and the Menu row, per platform.
abstract final class AppLockCopy {
  static const String title = 'Courtside IQ is locked';

  static String body({required bool ios}) => ios
      ? 'Use Face ID to see your players and games.'
      : 'Use your fingerprint to see your players and games.';

  static String unlock({required bool ios}) =>
      ios ? 'Unlock with Face ID' : 'Unlock with fingerprint';

  static String fallback({required bool ios}) =>
      ios ? 'Use passcode' : 'Use PIN';

  static String row({required bool ios}) =>
      ios ? 'Lock with Face ID' : 'Lock with fingerprint';

  /// Shown inside the system prompt on Android (and for Touch ID).
  static const String reason = 'Unlock to see your players and games.';
}
