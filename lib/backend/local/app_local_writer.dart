// The app's local writer - local-first LF9 (PR 4)
//
// The one LocalWriter the app uses, on the shared on-device database. Only
// reached with the local-first switch on; with it off every save still goes
// to Supabase exactly as before.

import 'dart:async' show unawaited;

import '/courtside_iq/game_sync/pending_game.dart';
import '/courtside_iq/local_store/local_writer.dart';
import '/features/games/games_revision.dart';
import '/features/home/entitlement_status.dart';
import 'app_local_insights.dart';
import 'local_database.dart';

/// Premium from RevenueCat, as the gates read it. Null when it could not be
/// read, which the writer treats as "allow" (see local_writer.dart).
Future<bool?> _isPremium() async {
  final status = await tryFetchEntitlementStatus();
  return status == null ? null : status == EntitlementStatus.premium;
}

final LocalWriter appLocalWriter = LocalWriter(
  () => LocalDatabase.instance,
  isPremium: _isPremium,
);

/// The queue's uploader with the switch on: saves the game on the phone, then
/// has the phone's model write its note (LF13).
///
/// The note is written in the background: saving never waits on the model.
/// When it lands, the game screens are told to reload. When no note can be
/// written (no model on this phone, or every reply failed the fact check) the
/// game shows the same "no insight yet" state as a failed generation today.
Future<void> savePendingGameLocally(PendingGame game) async {
  await appLocalWriter.saveGame(
    gameRow: game.gameRow,
    statsRow: game.statsRow,
    eventRows: game.eventRows,
  );
  unawaited(_writeInsight(game.statsId));
}

Future<void> _writeInsight(String statsId) async {
  try {
    if (await appLocalInsights.writeGameInsight(statsId)) notifyGamesChanged();
  } catch (_) {
    // A note that fails to write is not a failed save; the game is stored.
  }
}
