// Backup flows — local-first LF17 (PR 3)
//
// What happens after a tap on a YOUR DATA row (Menu 1390:6513) or on the
// "Keep a backup" sheet. Every dialog here is an approved frame in Local-first
// (2.2) › 3 · Menu & your data:
//
//   Replace what's on this phone?   1410:6874  (only when it has players)
//   Delete all data?                1410:6884
//   Backup saved                    1410:6894
//   Everything is back              1410:6902
//   That file couldn't be opened    1410:6910
//
// The service calls are injectable so the flows are tested without a phone.

import 'package:flutter/material.dart';

import '/backend/local/backup_service.dart' as svc;
import '/backend/local/local_first_flag.dart';
import '/backend/local/phone_move.dart';
import '/courtside_iq/design/components/ci_confirm_dialog.dart';
import '/courtside_iq/local_store/backup.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';
import 'backup_reminder_sheet.dart';

/// The device calls the flows make. Tests pass fakes.
class BackupActions {
  const BackupActions({
    this.save = svc.saveBackupFile,
    this.pick = svc.pickBackupFile,
    this.needsConfirm = svc.phoneNeedsReplaceConfirm,
    this.open = svc.openBackup,
    this.deleteAll = svc.deleteAllPhoneData,
    this.reminder = svc.backupReminderState,
    this.snooze = svc.snoozeBackupReminderNow,
  });

  final Future<bool> Function({DateTime? now}) save;
  final Future<ParsedBackup?> Function() pick;
  final Future<bool> Function() needsConfirm;
  final Future<void> Function(ParsedBackup) open;
  final Future<void> Function() deleteAll;
  final Future<({bool due, int games})> Function() reminder;
  final Future<void> Function() snooze;
}

/// "Save a backup file". True when it was saved.
Future<bool> runSaveBackup(
  BuildContext context, {
  BackupActions actions = const BackupActions(),
  Rect? shareOrigin,
}) async {
  final bool saved;
  try {
    saved = await actions.save();
  } catch (_) {
    // The dialog failing to open is rare and leaves nothing changed; the row
    // is still there to try again.
    return false;
  }
  if (!saved || !context.mounted) return saved;
  await showCiAlertDialog(
    context,
    title: 'Backup saved',
    message: 'Open it on any phone to bring your players and games back.',
  );
  return true;
}

Future<void> _couldNotOpen(BuildContext context) => showCiAlertDialog(
  context,
  title: 'That file couldn’t be opened',
  message:
      'It doesn’t look like a Courtside IQ backup. Nothing on this '
      'phone was changed.',
);

/// "Open a backup file". True when a backup was opened.
Future<bool> runOpenBackup(
  BuildContext context, {
  BackupActions actions = const BackupActions(),
}) async {
  final ParsedBackup? backup;
  try {
    backup = await actions.pick();
  } catch (_) {
    if (context.mounted) await _couldNotOpen(context);
    return false;
  }
  if (backup == null || !context.mounted) return false;

  // An empty phone (a new one) has nothing to lose, so it opens straight away.
  if (await actions.needsConfirm()) {
    if (!context.mounted) return false;
    final ok = await showCiConfirmDialog(
      context,
      title: 'Replace what’s on this phone?',
      message:
          'The players and games in this backup will replace everything '
          'on this phone now. This can’t be undone.',
      confirmLabel: 'Open backup',
    );
    if (!ok) return false;
  }

  try {
    await actions.open(backup);
  } catch (_) {
    // The open is one transaction: a failure left the phone as it was.
    if (context.mounted) await _couldNotOpen(context);
    return false;
  }
  if (!context.mounted) return true;
  await showCiAlertDialog(
    context,
    title: 'Everything is back',
    message: 'The players and games from your backup are on this phone now.',
  );
  if (context.mounted) context.goNamed(HomeWidget.routeName);
  return true;
}

/// "Delete all data". True when it was deleted.
Future<bool> runDeleteAllData(
  BuildContext context, {
  BackupActions actions = const BackupActions(),
}) async {
  final ok = await showCiConfirmDialog(
    context,
    title: 'Delete all data?',
    message:
        'Every player, game and photo on this phone will be removed. '
        'Save a backup first if you might want them back. This can’t be '
        'undone.',
    confirmLabel: 'Delete everything',
  );
  if (!ok) return false;
  await actions.deleteAll();
  if (context.mounted) context.goNamed(OnBoardWidget.routeName);
  return true;
}

/// Shows "Keep a backup" when it is due. Local-first phones only, and only
/// once the phone is home (a parent mid-move has nothing to back up yet).
Future<void> maybeShowBackupReminder(
  BuildContext context, {
  BackupActions actions = const BackupActions(),
  bool? enabled,
}) async {
  if (!(enabled ?? (kLocalFirstBuild && phoneSettled))) return;
  final ({bool due, int games}) state;
  try {
    state = await actions.reminder();
  } catch (_) {
    return;
  }
  if (!state.due || !context.mounted) return;
  final choice = await showBackupReminder(context, games: state.games);
  if (!context.mounted) return;
  if (choice == BackupReminderChoice.save) {
    final saved = await runSaveBackup(context, actions: actions);
    if (!saved) await actions.snooze();
  } else {
    await actions.snooze();
  }
}
