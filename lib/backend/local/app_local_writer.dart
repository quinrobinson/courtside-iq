// The app's local writer - local-first LF9 (PR 4)
//
// The one LocalWriter the app uses, on the shared on-device database. Only
// reached with the local-first switch on; with it off every save still goes
// to Supabase exactly as before.

import '/courtside_iq/game_sync/pending_game.dart';
import '/courtside_iq/local_store/local_writer.dart';
import '/features/home/entitlement_status.dart';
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

/// The queue's uploader with the switch on: saves the game on the phone.
///
/// No insight is requested. On-device insights arrive with LF13; until then a
/// game saved here shows the same "no insight yet" state as one whose insight
/// failed to generate.
Future<void> savePendingGameLocally(PendingGame game) =>
    appLocalWriter.saveGame(
      gameRow: game.gameRow,
      statsRow: game.statsRow,
      eventRows: game.eventRows,
    );
