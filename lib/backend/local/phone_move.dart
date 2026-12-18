// Phone move, app side - local-first LF17 (PR 1)
//
// Decides whether THIS phone owes a move, runs it, and flips the local-first
// switch (see local_first_flag.dart) when it finishes. The rules of the move
// itself live in lib/courtside_iq/local_store/move_to_phone.dart; the screens
// in lib/features/move/.
//
// WHERE A PHONE STANDS, in a local-first build:
//
//   settled (moved or started fresh)   home: reads and writes the phone
//   nobody signed in                   home: a new parent, nothing to bring
//   signed in, move not finished       server: as the live app, until the move
//                                      finishes; tried again every launch
//
// Read once at launch, so every check after that is synchronous.

import '/backend/supabase/supabase.dart';
import '/backend/supabase/supabase_row_source.dart';
import '/courtside_iq/local_store/move_to_phone.dart';
import '/features/games/games_revision.dart';
import '/features/players/players_revision.dart';
import 'local_database.dart';
import 'local_first_flag.dart';

String? _moveStatus;

String? get _signedInUid {
  try {
    return SupaFlow.client.auth.currentUser?.id;
  } catch (_) {
    return null;
  }
}

/// True while a signed-in parent's games have not reached this phone.
bool get phoneMoveOwed =>
    kLocalFirstBuild && _moveStatus == null && _signedInUid != null;

void _settleSwitch() => setPhoneIsHome(!phoneMoveOwed);

/// Reads where this phone stands. Call once at launch, after Supabase starts
/// and before anything reads data. Does nothing outside a local-first build.
Future<void> loadPhoneMoveState() async {
  if (!kLocalFirstBuild) return;
  try {
    _moveStatus = await readMoveStatus(await LocalDatabase.instance);
  } catch (_) {
    // An unreadable phone database is treated as "not moved": the parent stays
    // on the server, which is where their games safely are.
    _moveStatus = null;
  }
  _settleSwitch();
}

/// Called by the developer copy-down after it fills a test phone.
void notePhoneSettled(String status) {
  _moveStatus = status;
  _settleSwitch();
}

/// What the move screens need. Injected in tests.
abstract class MovePolicy {
  /// Synchronous on purpose: a phone that owes nothing (every store build
  /// today) shows the app on the very first frame, with no hold.
  bool get owed;

  Future<MoveResult> run({
    void Function(double fraction)? onProgress,
    void Function(int players, int games)? onCounts,
  });

  /// "Try later": stay on the server for this session.
  void later();
}

class PhoneMovePolicy implements MovePolicy {
  const PhoneMovePolicy();

  @override
  bool get owed {
    // The parent may have signed in since launch (the old sign-in screens are
    // still there until PR 2), so ask again rather than trusting launch.
    _settleSwitch();
    return phoneMoveOwed;
  }

  @override
  Future<MoveResult> run({
    void Function(double fraction)? onProgress,
    void Function(int players, int games)? onCounts,
  }) async {
    final uid = _signedInUid;
    if (uid == null) throw const MoveFailed('signed out');
    final result = await moveAccountToPhone(
      remote: const SupabaseRowSource(),
      db: await LocalDatabase.instance,
      userId: uid,
      onProgress: onProgress,
      onCounts: onCounts,
    );
    notePhoneSettled(kMoveDone);
    // Anything already built read the server; have it read the phone now.
    notifyPlayersChanged();
    notifyGamesChanged();
    return result;
  }

  @override
  void later() => setPhoneIsHome(false);
}
