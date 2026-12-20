// LF17 PR 3: what happens after a YOUR DATA tap, and the reminder.
//
// Each flow is held to its approved dialogs (1410:6874-6910) and to its one
// promise: nothing is replaced or deleted without an explicit confirm, and a
// bad file says so without touching the phone.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:courtside_i_q/courtside_iq/design/ci_theme.dart';
import 'package:courtside_i_q/courtside_iq/local_store/backup.dart';
import 'package:courtside_i_q/features/menu/backup_flows.dart';
import 'package:courtside_i_q/index.dart';

const _backup = ParsedBackup(tables: {}, meta: {}, photos: {}, createdAt: null);

class _Log {
  final calls = <String>[];
}

BackupActions _actions(
  _Log log, {
  bool saves = true,
  Object? pickResult = _backup,
  bool hasPlayers = true,
  bool openFails = false,
  ({bool due, int games}) reminder = (due: false, games: 0),
}) => BackupActions(
  save: ({now}) async {
    log.calls.add('save');
    return saves;
  },
  pick: () async {
    log.calls.add('pick');
    if (pickResult is BackupInvalid) throw pickResult;
    return pickResult as ParsedBackup?;
  },
  needsConfirm: () async => hasPlayers,
  open: (_) async {
    log.calls.add('open');
    if (openFails) throw const BackupInvalid('rows do not line up');
  },
  deleteAll: () async => log.calls.add('delete'),
  reminder: () async => reminder,
  snooze: () async => log.calls.add('snooze'),
);

Future<void> _pump(
  WidgetTester tester,
  Future<void> Function(BuildContext) onTap,
) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final router = GoRouter(
    initialLocation: '/start',
    routes: [
      GoRoute(
        path: '/start',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => onTap(context),
              child: const Text('GO'),
            ),
          ),
        ),
      ),
      GoRoute(
        name: HomeWidget.routeName,
        path: HomeWidget.routePath,
        builder: (_, __) => const Text('HOME'),
      ),
      GoRoute(
        name: OnBoardWidget.routeName,
        path: OnBoardWidget.routePath,
        builder: (_, __) => const Text('ONBOARD'),
      ),
    ],
  );
  await tester.pumpWidget(
    MaterialApp.router(theme: CiTheme.base(), routerConfig: router),
  );
  await tester.tap(find.text('GO'));
  await tester.pumpAndSettle();
}

void main() {
  group('Save a backup file', () {
    testWidgets('a saved file says so', (tester) async {
      final log = _Log();
      await _pump(tester, (c) => runSaveBackup(c, actions: _actions(log)));
      expect(find.text('Backup saved'), findsOneWidget);
    });
    testWidgets('cancelling the Save to dialog says nothing', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => runSaveBackup(c, actions: _actions(log, saves: false)),
      );
      expect(find.text('Backup saved'), findsNothing);
    });
  });

  group('Open a backup file', () {
    testWidgets('a phone with players asks first, and Cancel changes nothing', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, (c) => runOpenBackup(c, actions: _actions(log)));
      expect(find.text('Replace what’s on this phone?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(log.calls, ['pick']);
    });

    testWidgets('confirming opens it, says so, and goes to Today', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, (c) => runOpenBackup(c, actions: _actions(log)));
      await tester.tap(find.text('Open backup'));
      await tester.pumpAndSettle();
      expect(log.calls, ['pick', 'open']);
      expect(find.text('Everything is back'), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('an empty phone opens straight away', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => runOpenBackup(c, actions: _actions(log, hasPlayers: false)),
      );
      expect(find.text('Replace what’s on this phone?'), findsNothing);
      expect(log.calls, ['pick', 'open']);
      expect(find.text('Everything is back'), findsOneWidget);
    });

    testWidgets('a bad file says so and opens nothing', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => runOpenBackup(
          c,
          actions: _actions(
            log,
            pickResult: const BackupInvalid('not a backup'),
          ),
        ),
      );
      expect(find.text('That file couldn’t be opened'), findsOneWidget);
      expect(log.calls, ['pick']);
    });

    testWidgets('an open that fails partway says so', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => runOpenBackup(
          c,
          actions: _actions(log, hasPlayers: false, openFails: true),
        ),
      );
      expect(find.text('That file couldn’t be opened'), findsOneWidget);
      expect(find.text('Everything is back'), findsNothing);
    });

    testWidgets('backing out of the picker does nothing', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => runOpenBackup(c, actions: _actions(log, pickResult: null)),
      );
      expect(find.byType(Dialog), findsNothing);
      expect(log.calls, ['pick']);
    });
  });

  group('Delete all data', () {
    testWidgets('asks first, and Cancel deletes nothing', (tester) async {
      final log = _Log();
      await _pump(tester, (c) => runDeleteAllData(c, actions: _actions(log)));
      expect(find.text('Delete all data?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(log.calls, isEmpty);
    });
    testWidgets('confirming deletes and returns to onboarding', (tester) async {
      final log = _Log();
      await _pump(tester, (c) => runDeleteAllData(c, actions: _actions(log)));
      await tester.tap(find.text('Delete everything'));
      await tester.pumpAndSettle();
      expect(log.calls, ['delete']);
      expect(find.text('ONBOARD'), findsOneWidget);
    });
  });

  group('the reminder', () {
    testWidgets('not due: no sheet', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) =>
            maybeShowBackupReminder(c, actions: _actions(log), enabled: true),
      );
      expect(find.text('Keep a backup'), findsNothing);
    });
    testWidgets('due: shows the count, Not now snoozes', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => maybeShowBackupReminder(
          c,
          actions: _actions(log, reminder: (due: true, games: 10)),
          enabled: true,
        ),
      );
      expect(find.text('Keep a backup'), findsOneWidget);
      expect(
        find.text('You’ve logged 10 games. Save a copy you can keep.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(log.calls, ['snooze']);
    });
    testWidgets('due: Save a backup file saves', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => maybeShowBackupReminder(
          c,
          actions: _actions(log, reminder: (due: true, games: 10)),
          enabled: true,
        ),
      );
      await tester.tap(find.text('Save a backup file'));
      await tester.pumpAndSettle();
      expect(log.calls, ['save']);
      expect(find.text('Backup saved'), findsOneWidget);
    });
    testWidgets('store builds never show it', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        (c) => maybeShowBackupReminder(
          c,
          actions: _actions(log, reminder: (due: true, games: 10)),
          enabled: false,
        ),
      );
      expect(find.text('Keep a backup'), findsNothing);
    });
  });
}
