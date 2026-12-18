// Move to phone - local-first LF17 (PR 1)
//
// The one-time move of an existing parent's games from Supabase onto their
// phone, the first time the local-first version opens. Pure Dart and tested on
// a computer; the screens and the launch check live in lib/features/move/.
//
// THE RULES, from the runbook (§6 L3) and decision D1:
//
// - NEVER DELETES OR CHANGES ANYTHING ON THE SERVER. Only reads. The cloud copy
//   stays through the sunset window whatever happens here.
// - ALL OR NOTHING ON THE PHONE. copyDown writes in one transaction, and if the
//   counts do not match afterwards the phone is emptied again. A parent is
//   never left with half their games.
// - CHECKED BY COUNTING. After the copy, the server is read a second time and
//   its players and games are counted against the phone, and every table on
//   the phone is counted against what was written. Any difference is a failed
//   move, and the app stays on the server and tries again next launch.
// - ONCE. When it succeeds the phone records it in local_meta, and the move
//   never runs again: running it twice would replace games logged since.
// - NEVER OVER A PHONE THAT ALREADY HAS PLAYERS. copyDown replaces what is on
//   the phone, so a phone with its own players is refused rather than wiped.
// - THE OLD ACCOUNT ID IS KEPT so purchases (RevenueCat) still find the parent
//   after sign-in goes away (LF17 PR 2).

import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:uuid/uuid.dart';

import 'copy_down.dart';
import 'row_source.dart';

/// local_meta key: 'done' once the move succeeded, 'fresh' when the parent
/// chose to start fresh instead. Absent while a move is still owed.
const String kMoveStatusKey = 'move_status';
const String kMoveDone = 'done';
const String kMoveFresh = 'fresh';

/// local_meta key: the Supabase user id the games came from. Kept for
/// RevenueCat, which knows a subscriber by that id.
const String kMoveOwnerKey = 'move_owner_uid';

/// local_meta keys: when the move finished, and the per-table counts.
/// A random id made on this phone for a parent who never had an account
/// (LF17 PR 2). Keys the per-parent "seen" flags (first-run, what's new). Not
/// sent to RevenueCat: a parent with no account buys anonymously.
const String kPhoneOwnerKey = 'phone_owner_id';

const String kMoveAtKey = 'move_at';
const String kMoveCountsKey = 'move_counts';

/// What a finished move brought over. [players] and [games] are what the
/// screens show ("3 players and 42 games").
class MoveResult {
  const MoveResult(this.counts);
  final CopyDownCounts counts;
  int get players => counts['players'] ?? 0;
  int get games => counts['games'] ?? 0;
}

/// A move that did not finish. The phone holds none of the account's data and
/// the server is untouched.
class MoveFailed implements Exception {
  const MoveFailed(this.reason);
  final String reason;
  @override
  String toString() => 'MoveFailed: $reason';
}

/// Reads one local_meta value, or null.
Future<String?> readLocalMeta(DatabaseExecutor db, String key) async {
  final rows = await db.query(
    'local_meta',
    columns: ['value'],
    where: 'key = ?',
    whereArgs: [key],
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first['value'] as String?;
}

Future<void> _writeMeta(DatabaseExecutor db, String key, String value) =>
    db.insert('local_meta', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

/// 'done', 'fresh', or null when this phone still owes a move.
Future<String?> readMoveStatus(DatabaseExecutor db) =>
    readLocalMeta(db, kMoveStatusKey);

/// Records a finished move. Also used by the developer copy-down, which fills a
/// test phone the same way.
Future<void> recordMoveDone(
  DatabaseExecutor db, {
  required String ownerUid,
  required CopyDownCounts counts,
  DateTime? at,
}) async {
  await _writeMeta(db, kMoveOwnerKey, ownerUid);
  await _writeMeta(
    db,
    kMoveAtKey,
    (at ?? DateTime.now()).toUtc().toIso8601String(),
  );
  await _writeMeta(db, kMoveCountsKey, jsonEncode(counts));
  await _writeMeta(db, kMoveStatusKey, kMoveDone);
}

/// The account uid a finished move came from, or null.
Future<String?> readMovedOwner(DatabaseExecutor db) async {
  final uid = await readLocalMeta(db, kMoveOwnerKey);
  return (uid == null || uid.isEmpty) ? null : uid;
}

/// Who owns this phone's data: the moved account's uid when there was a move
/// (so flags a parent already set under their account still apply), otherwise
/// a random id made once and kept.
Future<String> readOrMakePhoneOwner(DatabaseExecutor db) async {
  final moved = await readMovedOwner(db);
  if (moved != null) return moved;
  final existing = await readLocalMeta(db, kPhoneOwnerKey);
  if (existing != null && existing.isNotEmpty) return existing;
  final id = const Uuid().v4();
  await _writeMeta(db, kPhoneOwnerKey, id);
  return id;
}

/// The parent chose "Start fresh instead": the phone becomes home with nothing
/// on it, and no move is attempted again.
Future<void> recordStartFresh(DatabaseExecutor db) =>
    _writeMeta(db, kMoveStatusKey, kMoveFresh);

Future<int> _count(DatabaseExecutor db, String table) async =>
    firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')) ?? 0;

/// Moves [userId]'s games from [remote] onto [db]. See the rules above.
///
/// [onProgress] gets a fraction from 0 to 1 as the move goes, and the player
/// and game counts as soon as they are known, for the Copying screen.
Future<MoveResult> moveAccountToPhone({
  required RowSource remote,
  required Database db,
  required String userId,
  void Function(double fraction)? onProgress,
  void Function(int players, int games)? onCounts,
}) async {
  if (await readMoveStatus(db) != null) {
    throw StateError('this phone has already settled its move');
  }
  if (await _count(db, 'players') > 0) {
    throw StateError(
      'this phone already has players; refusing to replace them',
    );
  }

  // 1. Copy. Reads everything first, then writes in one transaction, so a
  //    failed read or write leaves the phone as it was.
  final CopyDownCounts counts;
  try {
    counts = await copyDown(
      remote: remote,
      db: db,
      userId: userId,
      onProgress: onProgress == null ? null : (f) => onProgress(f * 0.8),
      onCounts: onCounts,
    );
  } catch (e) {
    throw MoveFailed('copy: $e');
  }

  // 2. Check by counting, against a second read of the server.
  try {
    final serverPlayers = await remote.select(
      RowQuery('players', 'id', eq: {'user_id': userId}),
    );
    final playerIds = {for (final p in serverPlayers) p['id']};
    final serverGames = await remote.select(
      RowQuery('games', 'id,player_id', eq: {'user_id': userId}),
    );
    // Games whose player is gone on the server are skipped by the copy (the
    // screens never showed them), so they are not expected on the phone.
    final expectedGames = serverGames
        .where(
          (g) => g['player_id'] == null || playerIds.contains(g['player_id']),
        )
        .length;
    onProgress?.call(0.9);

    final problems = <String>[];
    if (await _count(db, 'players') != serverPlayers.length) {
      problems.add('players');
    }
    if (await _count(db, 'games') != expectedGames) problems.add('games');
    for (final table in kCopyDownTables) {
      if (await _count(db, table) != (counts[table] ?? 0)) {
        problems.add('$table on the phone');
      }
    }
    if (problems.isNotEmpty) {
      throw MoveFailed('counts differ: ${problems.toSet().join(', ')}');
    }
  } catch (e) {
    // Empty the phone again so the next launch starts clean. Deleting players
    // cascades to everything that hangs off them.
    await db.transaction((txn) async {
      await txn.delete('players');
      await txn.delete('games');
    });
    if (e is MoveFailed) rethrow;
    throw MoveFailed('check: $e');
  }

  // 3. Settle it, so it never runs again.
  await db.transaction(
    (txn) => recordMoveDone(txn, ownerUid: userId, counts: counts),
  );
  onProgress?.call(1);
  return MoveResult(counts);
}
