// Copy-down - local-first LF9 (PR 5)
//
// Copies one account's data from Supabase into the on-device database, as it
// is: players, games, stats, taps, teams, tournaments, player insights and
// trend snapshots.
//
// TODAY a developer tool: it fills the phone with a TEST account's real games
// so the LF10 device check compares like with like. LATER the core of the
// existing-parent move (LF17), which is why it lives here, is pure Dart, and
// is tested.
//
// SNAPSHOTS AND INSIGHTS ARE COPIED, NOT RECOMPUTED. A parent's trend history
// was written game by game as they logged; recomputing it now would use
// today's birth date and today's prior snapshot and could move numbers they
// have already seen. Copying keeps the history exactly as it was.
//
// REPLACES the phone's data, in one transaction: all of it lands or none of
// it does, and running it twice gives the same phone.

import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import 'local_schema.dart';
import 'row_source.dart';

/// How many rows of each table were copied.
typedef CopyDownCounts = Map<String, int>;

/// Tables in the order they are written: every table after its parents.
const List<String> kCopyDownTables = [
  'players',
  'games',
  'player_game_stats',
  'stat_events',
  'player_teams',
  'game_events',
  'player_development_insights',
  'player_trend_snapshots',
];

const Set<String> _kTimestampColumns = {
  'created_at',
  'started_at',
  'ended_at',
  'recorded_at',
};

/// Supabase caps how long a request URL can be; ids are fetched in batches.
const int _kInBatch = 100;

/// Copies [userId]'s data from [remote] into [db], replacing what is there.
///
/// [onProgress] gets a fraction from 0 to 1 as each table is read and once the
/// write lands. [onCounts] gets the player and game counts as soon as they are
/// read, before the rest, so a screen can say what is coming.
Future<CopyDownCounts> copyDown({
  required RowSource remote,
  required Database db,
  required String userId,
  void Function(double fraction)? onProgress,
  void Function(int players, int games)? onCounts,
}) async {
  // Reads are most of the time: 8 tables, then one write.
  var step = 0;
  void advance() =>
      onProgress?.call(++step / (kCopyDownTables.length + 1));
  if (remote.isLocal) {
    throw ArgumentError('copy-down reads from Supabase, not the phone');
  }
  if (userId.isEmpty) throw ArgumentError('no signed-in account');

  // --- read everything first, so a failed read changes nothing on the phone
  Future<List<Map<String, dynamic>>> byOwner(String table) =>
      remote.select(RowQuery(table, '*', eq: {'user_id': userId}));

  Future<List<Map<String, dynamic>>> byIds(
    String table,
    String column,
    List<String> ids,
  ) async {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += _kInBatch) {
      final batch = ids.sublist(i, (i + _kInBatch).clamp(0, ids.length));
      out.addAll(
        await remote.select(
          RowQuery(table, '*', inColumn: column, inValues: batch),
        ),
      );
    }
    return out;
  }

  final players = await byOwner('players');
  advance();
  final playerIds = [for (final p in players) p['id'] as String];
  final games = await byOwner('games');
  advance();
  final gameIds = [for (final g in games) g['id'] as String];
  onCounts?.call(players.length, games.length);

  Future<List<Map<String, dynamic>>> next(
    String table,
    String column,
    List<String> ids,
  ) async {
    final rows = await byIds(table, column, ids);
    advance();
    return rows;
  }

  final fetched = <String, List<Map<String, dynamic>>>{
    'players': players,
    'games': games,
    'player_game_stats': await next('player_game_stats', 'game_id', gameIds),
    'stat_events': await next('stat_events', 'game_id', gameIds),
    'player_teams': await next('player_teams', 'player_id', playerIds),
    'game_events': await next('game_events', 'player_id', playerIds),
    'player_development_insights': await next(
      'player_development_insights',
      'player_id',
      playerIds,
    ),
    'player_trend_snapshots': await next(
      'player_trend_snapshots',
      'player_id',
      playerIds,
    ),
  };

  // --- then write it all, or nothing
  final counts = <String, int>{};
  await db.transaction((txn) async {
    // Children first is not needed: deleting players cascades to everything
    // that hangs off them. Games with no player (none expected) go too.
    await txn.delete('players');
    await txn.delete('games');

    for (final table in kCopyDownTables) {
      final columns = await _localColumns(txn, table);
      var n = 0;
      for (final row in fetched[table]!) {
        // A child row whose parent was not copied (an orphan on the server)
        // would break a foreign key; it is skipped, as the screens never
        // showed it anyway.
        if (!_hasParent(table, row, playerIds.toSet(), gameIds.toSet())) {
          continue;
        }
        await txn.insert(table, _toLocal(row, columns));
        n++;
      }
      counts[table] = n;
    }
  });
  advance();
  return counts;
}

bool _hasParent(
  String table,
  Map<String, dynamic> row,
  Set<String> players,
  Set<String> games,
) {
  final p = row['player_id'];
  final g =
      row['game_id'] ?? row['generated_at_game_id'] ?? row['as_of_game_id'];
  switch (table) {
    case 'players':
      return true;
    case 'games':
      return p == null || players.contains(p);
    case 'player_game_stats':
    case 'stat_events':
    case 'player_development_insights':
    case 'player_trend_snapshots':
      return players.contains(p) && games.contains(g);
    default:
      return p == null || players.contains(p);
  }
}

Future<Set<String>> _localColumns(Transaction txn, String table) async {
  final info = await txn.rawQuery('PRAGMA table_info($table)');
  return {for (final c in info) c['name'] as String};
}

/// Keeps the columns the phone has (dropping user_id and anything newer) and
/// stores values the way the phone does.
Map<String, Object?> _toLocal(Map<String, dynamic> row, Set<String> columns) {
  final out = <String, Object?>{};
  for (final e in row.entries) {
    if (!columns.contains(e.key)) continue;
    final v = e.value;
    out[e.key] = switch (v) {
      null => null,
      bool b => b ? 1 : 0,
      Map() || List() => jsonEncode(v),
      String s when _kTimestampColumns.contains(e.key) => toStoredTimestamp(
        DateTime.parse(s),
      ),
      _ => v,
    };
  }
  return out;
}
