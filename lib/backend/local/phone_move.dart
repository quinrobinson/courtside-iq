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

import 'dart:async';

import '/backend/supabase/supabase.dart';
import '/backend/supabase/supabase_row_source.dart';
import '/courtside_iq/local_store/move_to_phone.dart';
import '/features/games/games_revision.dart';
import '/features/players/players_revision.dart';
import 'backup_service.dart';
import 'local_database.dart';
import 'local_first_flag.dart';

String? _moveStatus;

/// The account uid this phone's data came from (null if it never moved).
String? _movedUid;

/// The phone's owner id: the moved uid, or one made on the phone.
String? _phoneOwner;

/// Who the app treats as "the parent" for per-parent flags (first-run, what's
/// new, birth-date nudge). The signed-in account when there is one; in a
/// local-first build with nobody signed in, this phone's owner id. Empty means
/// nobody, and the gates stay quiet, exactly as they did when signed out.
String get appOwnerId =>
    _signedInUid ?? (kLocalFirstBuild ? (_phoneOwner ?? '') : '');

/// The id purchases are made under. The signed-in account, or after a move the
/// account the games came from, so a past subscriber is still recognised.
/// Empty means anonymous: RevenueCat ties the purchase to the store account,
/// and Restore purchases finds it again.
String get purchasesUserId =>
    _signedInUid ?? (kLocalFirstBuild ? (_movedUid ?? '') : '');

String? get _signedInUid {
  try {
    return SupaFlow.client.auth.currentUser?.id;
  } catch (_) {
    return null;
  }
}

/// True while a signed-in parent's games have not reached this phone.
/// The phone is home and the app opens with nobody signed in: the move is
/// done, or the parent chose to start fresh (LF17 PR 2). The router treats this
/// like being signed in.
bool get phoneSettled => kLocalFirstBuild && _moveStatus != null;

/// "Get started" on Welcome, or "Start fresh instead" on Bring over: this phone
/// becomes home with nothing on it, and no move is ever attempted.
Future<void> startFreshOnPhone() async {
  await recordStartFresh(await LocalDatabase.instance);
  notePhoneSettled(kMoveFresh);
}

bool get phoneMoveOwed =>
    kLocalFirstBuild && _moveStatus == null && _signedInUid != null;

void _settleSwitch() => setPhoneIsHome(!phoneMoveOwed);

/// Reads where this phone stands. Call once at launch, after Supabase starts
/// and before anything reads data. Does nothing outside a local-first build.
Future<void> loadPhoneMoveState() async {
  if (!kLocalFirstBuild) return;
  try {
    final db = await LocalDatabase.instance;
    _moveStatus = await readMoveStatus(db);
    _movedUid = await readMovedOwner(db);
    _phoneOwner = await readOrMakePhoneOwner(db);
    // A moved parent whose photo download failed last time gets another try.
    if (_moveStatus == kMoveDone) unawaited(copyLinkedPhotosNow());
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
    _movedUid = uid;
    _phoneOwner = uid;
    notePhoneSettled(kMoveDone);
    // Player photos are still links to the server's storage; bring them onto
    // the phone now, while it is reachable (best effort, retried at launch).
    unawaited(copyLinkedPhotosNow());
    // D1: the account is not needed again. Signing out here means nothing on
    // the phone can reach the server by accident later. RevenueCat is left
    // signed in as this uid on purpose, so a past subscriber stays Premium.
    // A failure is harmless: the phone is already home either way.
    try {
      await SupaFlow.client.auth.signOut();
    } catch (_) {}
    // Anything already built read the server; have it read the phone now.
    notifyPlayersChanged();
    notifyGamesChanged();
    return result;
  }

  @override
  void later() => setPhoneIsHome(false);
}
