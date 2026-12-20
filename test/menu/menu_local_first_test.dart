// LF17 PR 2: the local-first Menu (1390:6513). No account exists, so nothing
// here may offer a profile, an account, or Log out.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:courtside_i_q/backend/local/backup_service.dart' show backupRevision;
import 'package:courtside_i_q/courtside_iq/design/ci_theme.dart';
import 'package:courtside_i_q/features/app_lock/app_lock_gate.dart';
import 'package:courtside_i_q/features/home/entitlement_status.dart';
import 'package:courtside_i_q/features/menu/account_repository.dart';
import 'package:courtside_i_q/features/menu/menu_page.dart';
import 'package:courtside_i_q/features/premium/entitlement_revision.dart';

Future<bool> _no() async => false;
Future<bool> _yes() async => true;
Future<void> _ignore(bool _) async {}

class _LockOff extends AppLockActions {
  const _LockOff()
      : super(isOn: _no, setOn: _ignore, canLock: _yes, unlock: _yes);
}

class _NoAccount implements AccountRepository {
  int loads = 0;
  @override
  Future<AccountProfile> load() async {
    loads++;
    return const AccountProfile();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<_NoAccount> _pump(
  WidgetTester tester, {
  EntitlementStatus status = EntitlementStatus.never,
  Future<EntitlementStatus> Function()? entitlement,
  Future<DateTime?> Function()? lastBackup,
  Future<bool> Function()? restore,
  AppLockActions appLock = const _LockOff(),
  bool isIos = true,
}) async {
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final repo = _NoAccount();
  await tester.pumpWidget(
    MaterialApp(
      theme: CiTheme.base(),
      home: MenuPage(
        localFirst: true,
        repository: repo,
        entitlementReader: entitlement ?? () async => status,
        versionReader: () async => 'Courtside IQ · v2.2.0 (Build 310)',
        lastBackupReader: lastBackup ?? () async => null,
        restorePurchases: restore ?? () async => false,
        appLock: appLock,
        isIos: isIos,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('carries the frame\'s groups and rows', (tester) async {
    await _pump(tester);
    expect(find.text('PREMIUM'), findsOneWidget);
    expect(find.text('YOUR DATA'), findsOneWidget);
    expect(find.text('SUPPORT'), findsOneWidget);
    for (final t in const [
      'Save a backup file',
      'Open a backup file',
      'Delete all data',
      'Never',
    ]) {
      expect(find.text(t), findsOneWidget, reason: '$t is missing');
    }
    for (final t in const [
      'Help Center',
      'Send Feedback',
      'Terms of Service',
      'Privacy Policy',
      'Courtside IQ · v2.2.0 (Build 310)',
    ]) {
      expect(find.text(t), findsOneWidget, reason: '$t is missing');
    }
    expect(find.text('Free'), findsOneWidget);
  });

  testWidgets('offers no account, profile or Log out', (tester) async {
    final repo = await _pump(tester);
    for (final gone in const [
      'Log out',
      'Your profile',
      'Your account',
      'Subscription',
      'ACCOUNT',
      'ABOUT',
    ]) {
      expect(find.text(gone), findsNothing, reason: '$gone should be gone');
    }
    expect(repo.loads, 0, reason: 'there is no account to read');
  });

  testWidgets('the Premium row reports the plan', (tester) async {
    await _pump(tester, status: EntitlementStatus.premium);
    expect(find.text('Premium'), findsNWidgets(2)); // the row and its value
  });

  testWidgets('the backup date updates when a backup is saved elsewhere',
      (tester) async {
    // The Menu is a tab the shell keeps alive; a save from Today's reminder
    // must still reach it (found on device 2026-12-18).
    DateTime? saved;
    await _pump(tester, lastBackup: () async => saved);
    expect(find.text('Never'), findsOneWidget);
    saved = DateTime(2026, 12, 18, 12);
    backupRevision.value++;
    await tester.pumpAndSettle();
    expect(find.text('Never'), findsNothing);
    expect(find.text('Dec 18'), findsOneWidget);
  });

  testWidgets('Restore purchases: found flips the row, none says so',
      (tester) async {
    // As RevenueCat does: after a restore that finds a purchase, reading
    // the customer again says Premium.
    var status = EntitlementStatus.never;
    await _pump(
      tester,
      entitlement: () async => status,
      restore: () async {
        status = EntitlementStatus.premium;
        return true;
      },
    );
    expect(find.text('Restore purchases'), findsOneWidget);
    await tester.tap(find.text('Restore purchases'));
    await tester.pumpAndSettle();
    expect(find.text('Free'), findsNothing);

    await _pump(tester, restore: () async => false);
    await tester.tap(find.text('Restore purchases'));
    await tester.pump();
    expect(find.text('Nothing to restore on this account.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a purchase made elsewhere updates the Premium row',
      (tester) async {
    // LF16 on the iPhone: a lifetime purchase from the paywall left this row
    // on "Expired" until the app restarted.
    var status = EntitlementStatus.lapsed;
    await _pump(tester, entitlement: () async => status);
    expect(find.text('Expired'), findsOneWidget);

    status = EntitlementStatus.premium;
    notifyEntitlementChanged();
    await tester.pumpAndSettle();
    expect(find.text('Expired'), findsNothing);
    expect(find.text('Premium'), findsNWidgets(2), reason: 'row label and value');
  });

  group('PRIVACY: App lock (LF17 PR 5)', () {
    testWidgets('shows the row, off by default', (tester) async {
      await _pump(tester);
      expect(find.text('PRIVACY'), findsOneWidget);
      expect(find.text('Lock with Face ID'), findsOneWidget);
    });

    testWidgets('Android says fingerprint', (tester) async {
      await _pump(tester, isIos: false);
      expect(find.text('Lock with fingerprint'), findsOneWidget);
    });

    testWidgets('turning on asks once, then saves', (tester) async {
      var on = false;
      var prompts = 0;
      await _pump(
        tester,
        appLock: AppLockActions(
          isOn: () async => on,
          setOn: (v) async => on = v,
          canLock: () async => true,
          unlock: () async {
            prompts++;
            return true;
          },
        ),
      );
      await tester.tap(find.text('Lock with Face ID'));
      await tester.pumpAndSettle();
      expect(prompts, 1);
      expect(on, isTrue);

      await tester.tap(find.text('Lock with Face ID'));
      await tester.pumpAndSettle();
      expect(prompts, 1, reason: 'turning off needs no check');
      expect(on, isFalse);
    });

    testWidgets('a failed check leaves it off', (tester) async {
      var on = false;
      await _pump(
        tester,
        appLock: AppLockActions(
          isOn: () async => on,
          setOn: (v) async => on = v,
          canLock: () async => true,
          unlock: () async => false,
        ),
      );
      await tester.tap(find.text('Lock with Face ID'));
      await tester.pumpAndSettle();
      expect(on, isFalse);
    });

    testWidgets('a phone with no passcode cannot turn it on', (tester) async {
      var on = false;
      var prompts = 0;
      await _pump(
        tester,
        appLock: AppLockActions(
          isOn: () async => on,
          setOn: (v) async => on = v,
          canLock: () async => false,
          unlock: () async {
            prompts++;
            return true;
          },
        ),
      );
      await tester.tap(find.text('Lock with Face ID'));
      await tester.pumpAndSettle();
      expect(on, isFalse);
      expect(prompts, 0);
    });
  });
}
