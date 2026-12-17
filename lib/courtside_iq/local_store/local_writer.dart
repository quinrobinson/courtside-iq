// Local writer - local-first LF9 (PR 4)
//
// Every save the app makes, against the on-device database. With the
// local-first switch on, this is the only thing that writes.
//
// SUPABASE DID THREE JOBS AFTER A SAVE THAT NOBODY CALLED. On the phone there
// is no server, so this file does them itself, in the same transaction as the
// save that needs them:
//
// 1. Box score from taps (`pgs_derive_from_events` and the `stat_events`
//    rederive triggers). When a game has play-by-play, its 17 box-score fields
//    are the rollup of the taps, whatever the stats row said.
// 2. The 5-game trend snapshot (`player_game_stats_snapshot_trg` on insert,
//    `pgs_refresh_snapshot_trg` when the box score changes). Same math as
//    Supabase via trend_snapshot.dart; same "insert, keep the first" rule.
// 3. The free limits (the players and games INSERT policies). Supabase was
//    the backstop behind the app's own gates; here the writer is. Premium
//    status comes from [isPremium]; when it cannot be read (null) the write is
//    ALLOWED, the same fail-open rule as game_allowance.dart: stopping a
//    paying parent from saving a game is worse than letting a free one keep a
//    fourth.
//
// UPSERTS NEVER USE SQLite's REPLACE. REPLACE deletes the old row first, and
// with foreign keys on that delete CASCADES: re-saving a game would wipe its
// stats, taps and snapshot. Every upsert here is INSERT ... ON CONFLICT(id)
// DO UPDATE, which is what Supabase's upsert does.
//
// Pure Dart: sqflite_common and uuid only, so tests run it on a computer.

import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';

import '../game_sync/game_upload_steps.dart' show GameLimitRefusal;
import '../player_gating.dart'
    show kFreeGameLimit, kFreePlayerLimit, kPremiumPlayerLimit;
import '../stat_event_rollup.dart';
import '../trend_snapshot.dart';
import 'local_schema.dart';

/// A player save the free or premium player limit refused. The screens show
/// the same message they showed for Supabase's refusal.
class PlayerLimitRefusal implements Exception {
  const PlayerLimitRefusal();
  @override
  String toString() => 'PlayerLimitRefusal: player limit reached';
}

/// Columns a screen may change on a player. Anything else is refused, so a
/// typo fails in a test instead of quietly writing nothing.
const Set<String> kEditablePlayerColumns = {
  'first_name',
  'last_name',
  'player_position',
  'team_name',
  'player_profile_pic',
  'birth_date',
};

/// The local columns of each table a game save writes. The tracker builds
/// rows for Supabase, which also has `user_id`; that and anything else not
/// listed is dropped.
const Set<String> _kLocalGameColumns = {
  'id',
  'created_at',
  'opponent_team',
  'game_live',
  'player_id',
  'player_team_name',
  'event_name',
  'event_type',
  'started_at',
  'ended_at',
};

const Set<String> _kLocalStatsColumns = {
  'id',
  'game_id',
  'player_id',
  ...kDerivedStatColumns,
  'game_insights',
};

const Set<String> _kLocalEventColumns = {
  'id',
  'game_id',
  'player_id',
  'event_type',
  'sequence_no',
  'recorded_at',
  'elapsed_ms',
  'source',
  'status',
  'confidence',
  'attributes',
  'clip_ref',
  'merged_into',
};

const Set<String> _kTimestampColumns = {
  'created_at',
  'started_at',
  'ended_at',
  'recorded_at',
};

const Set<String> _kJsonColumns = {'attributes', 'clip_ref', 'game_insights'};

class LocalWriter {
  LocalWriter(
    this._open, {
    Future<bool?> Function()? isPremium,
    String Function()? newId,
  }) : _isPremium = isPremium ?? (() async => null),
       _newId = newId ?? const Uuid().v4;

  final Future<Database> Function() _open;
  final Future<bool?> Function() _isPremium;
  final String Function() _newId;

  // ---------------------------------------------------------------- players

  /// Adds a player and returns its new id.
  ///
  /// Throws [PlayerLimitRefusal] when the parent is at their limit.
  Future<String> addPlayer({
    required String firstName,
    String? lastName,
    required String position,
    String? birthDate,
  }) async {
    final premium = await _isPremium();
    final db = await _open();
    return db.transaction((txn) async {
      final count = await _count(txn, 'SELECT COUNT(*) FROM players');
      final limit = switch (premium) {
        true => kPremiumPlayerLimit,
        false => kFreePlayerLimit,
        null => null,
      };
      if (limit != null && count >= limit) throw const PlayerLimitRefusal();

      final id = _newId();
      await txn.insert('players', {
        'id': id,
        'first_name': firstName,
        'last_name': lastName,
        'player_position': position,
        'birth_date': birthDate,
      });
      return id;
    });
  }

  /// Changes the given columns on one player. A null value clears the column.
  Future<void> updatePlayer(
    String playerId,
    Map<String, Object?> changes,
  ) async {
    if (changes.isEmpty) return;
    for (final c in changes.keys) {
      if (!kEditablePlayerColumns.contains(c)) {
        throw ArgumentError.value(c, 'column', 'not editable on a player');
      }
    }
    final db = await _open();
    await db.transaction((txn) async {
      await txn.update(
        'players',
        changes,
        where: 'id = ?',
        whereArgs: [playerId],
      );
      // A birth date moves every snapshot's tier counts, but Supabase does
      // NOT recompute old snapshots when one is added, and neither does this:
      // a parent's history must read the same on the phone as it did there.
    });
  }

  /// Deletes a player and everything that belongs to them: games, stats,
  /// taps, teams, tournaments, insights and snapshots all cascade.
  Future<void> deletePlayer(String playerId) async {
    final db = await _open();
    await db.delete('players', where: 'id = ?', whereArgs: [playerId]);
  }

  // ------------------------------------------------- teams and tournaments

  Future<int> addTeam(String playerId, String name) async {
    final db = await _open();
    return db.insert('player_teams', {
      'player_id': playerId,
      'team_name': name,
    });
  }

  Future<void> removeTeam(int id) async {
    final db = await _open();
    await db.delete('player_teams', where: 'id = ?', whereArgs: [id]);
  }

  /// [storedType] is the stored label, "Short-Term" or "Long-Term".
  Future<int> addTournament(
    String playerId,
    String name,
    String storedType,
  ) async {
    final db = await _open();
    return db.insert('game_events', {
      'player_id': playerId,
      'event_name': name,
      'event_type': storedType,
    });
  }

  Future<void> removeTournament(int id) async {
    final db = await _open();
    await db.delete('game_events', where: 'id = ?', whereArgs: [id]);
  }

  // ------------------------------------------------------------------ games

  /// Deletes a game: its stats, taps, insights and snapshot cascade.
  ///
  /// Other games' snapshots are left as they are, as on Supabase.
  Future<void> deleteGame(String gameId) async {
    final db = await _open();
    await db.delete('games', where: 'id = ?', whereArgs: [gameId]);
  }

  /// Saves a finished game: the game, its taps and its stats, all or nothing.
  ///
  /// Safe to repeat with the same rows (the sync queue retries): every row is
  /// an upsert by its id, so a second save changes nothing.
  ///
  /// Throws [GameLimitRefusal] when a NEW game would pass the free limit, so
  /// the queue holds it exactly as it held Supabase's refusal.
  Future<void> saveGame({
    required Map<String, dynamic> gameRow,
    required Map<String, dynamic> statsRow,
    List<Map<String, dynamic>> eventRows = const [],
  }) async {
    final game = _localRow(gameRow, _kLocalGameColumns);
    final stats = _localRow(statsRow, _kLocalStatsColumns);
    final events = [
      for (final e in eventRows) _localRow(e, _kLocalEventColumns),
    ];
    final gameId = game['id'] as String?;
    final statsId = stats['id'] as String?;
    final playerId = stats['player_id'] as String?;
    if (gameId == null || statsId == null || playerId == null) {
      throw ArgumentError('a game needs a game id, stats id and player id');
    }
    if (stats['game_id'] != gameId) {
      throw ArgumentError('the stats row belongs to a different game');
    }

    final premium = await _isPremium();
    final db = await _open();
    await db.transaction((txn) async {
      final isNew = (await txn.query(
        'games',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [gameId],
      )).isEmpty;
      if (isNew && premium == false) {
        final count = await _count(txn, 'SELECT COUNT(*) FROM games');
        if (count >= kFreeGameLimit) throw const GameLimitRefusal();
      }

      await _upsert(txn, 'games', game);
      for (final e in events) {
        await _upsert(txn, 'stat_events', e);
      }

      // Job 1: the taps decide the box score whenever the game has any.
      final taps = await txn.query(
        'stat_events',
        columns: ['event_type', 'status', 'merged_into'],
        where: 'game_id = ? AND player_id = ?',
        whereArgs: [gameId, playerId],
      );
      final derived = deriveStatsRow(stats, [
        for (final t in taps) RollupEvent.fromRow(t),
      ]);

      final before = await txn.query(
        'player_game_stats',
        where: 'id = ?',
        whereArgs: [statsId],
      );
      await _upsert(txn, 'player_game_stats', derived);

      // Job 2: the trend snapshot as of this game.
      if (before.isEmpty) {
        await _writeSnapshot(txn, playerId, gameId);
      } else {
        final after = (await txn.query(
          'player_game_stats',
          where: 'id = ?',
          whereArgs: [statsId],
        )).single;
        if (derivedStatsChanged(before.single, after)) {
          await txn.delete(
            'player_trend_snapshots',
            where: 'player_id = ? AND as_of_game_id = ?',
            whereArgs: [playerId, gameId],
          );
          await _writeSnapshot(txn, playerId, gameId);
        }
      }
    });
  }

  // ---------------------------------------------------------------- helpers

  /// compute_trend_snapshot, then INSERT ... ON CONFLICT DO NOTHING.
  Future<void> _writeSnapshot(
    Transaction txn,
    String playerId,
    String asOfGameId,
  ) async {
    final player = await txn.query(
      'players',
      columns: ['birth_date'],
      where: 'id = ?',
      whereArgs: [playerId],
    );
    if (player.isEmpty) return;
    final birth = player.single['birth_date'] as String?;

    final rows = await txn.rawQuery(
      '''
      SELECT s.game_id, g.created_at, s.points, s.fg_attempt, s.ft_attempt,
             s.assist, s.turnover, s.steal, s.block, s.off_reb, s.def_reb
        FROM player_game_stats s
        JOIN games g ON g.id = s.game_id
       WHERE s.player_id = ?''',
      [playerId],
    );
    final games = [
      for (final r in rows)
        SnapshotGame(
          gameId: r['game_id'] as String,
          createdAt: DateTime.parse(r['created_at'] as String),
          points: _int(r['points']),
          fgAttempt: _int(r['fg_attempt']),
          ftAttempt: _int(r['ft_attempt']),
          assist: _int(r['assist']),
          turnover: _int(r['turnover']),
          steal: _int(r['steal']),
          block: _int(r['block']),
          offReb: _int(r['off_reb']),
          defReb: _int(r['def_reb']),
        ),
    ];

    final prior = await txn.query(
      'player_trend_snapshots',
      columns: ['rolling_ppsa'],
      where: 'player_id = ?',
      whereArgs: [playerId],
      orderBy: 'created_at DESC',
      limit: 1,
    );

    final values = computeTrendSnapshot(
      games: games,
      asOfGameId: asOfGameId,
      birthDate: birth == null ? null : DateTime.tryParse('${birth}T00:00:00Z'),
      priorRollingPpsa: prior.isEmpty
          ? null
          : (prior.single['rolling_ppsa'] as num?)?.toDouble(),
    );
    if (values == null) return;

    await txn.insert('player_trend_snapshots', {
      'id': _newId(),
      'player_id': playerId,
      'as_of_game_id': asOfGameId,
      ...values.toRow(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  /// INSERT, or on an existing id UPDATE the columns given. Never REPLACE.
  static Future<void> _upsert(
    Transaction txn,
    String table,
    Map<String, Object?> row,
  ) async {
    final cols = row.keys.toList();
    final updates = [
      for (final c in cols)
        if (c != 'id') '$c = excluded.$c',
    ];
    await txn.rawInsert(
      'INSERT INTO $table (${cols.join(', ')}) '
      'VALUES (${List.filled(cols.length, '?').join(', ')}) '
      '${updates.isEmpty ? 'ON CONFLICT(id) DO NOTHING' : 'ON CONFLICT(id) DO UPDATE SET ${updates.join(', ')}'}',
      [for (final c in cols) row[c]],
    );
  }

  /// Keeps only [allowed] columns and converts values to how the phone stores
  /// them: booleans as 0/1, timestamps in one sortable format, JSON as text.
  static Map<String, Object?> _localRow(
    Map<String, dynamic> row,
    Set<String> allowed,
  ) {
    final out = <String, Object?>{};
    for (final e in row.entries) {
      if (!allowed.contains(e.key)) continue;
      out[e.key] = _toStored(e.key, e.value);
    }
    return out;
  }

  static Object? _toStored(String column, Object? v) {
    if (v == null) return null;
    if (v is bool) return v ? 1 : 0;
    if (_kTimestampColumns.contains(column)) {
      // A timestamp with no zone is UTC, as Postgres reads it here.
      final text = v.toString();
      final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(text);
      final t = v is DateTime
          ? v
          : DateTime.tryParse(zoned ? text : '${text}Z');
      if (t == null) {
        throw ArgumentError.value(v, column, 'not a timestamp');
      }
      return toStoredTimestamp(t);
    }
    if (_kJsonColumns.contains(column) && v is! String) return jsonEncode(v);
    return v;
  }

  static int _int(Object? v) => v is num ? v.toInt() : 0;

  static Future<int> _count(DatabaseExecutor db, String sql) async {
    final rows = await db.rawQuery(sql);
    return (rows.single.values.first as num).toInt();
  }
}
