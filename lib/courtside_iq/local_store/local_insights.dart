// On-device insights stored on the phone - local-first LF13.
//
// The local twin of the two insight Edge Functions: read the facts from the
// on-device database, have the on-device engine write the note, store it in
// the same column and shape the servers use. Only reached with the
// local-first switch on.
//
// Caching rule, unchanged from today: a game's note is written once, when the
// game is saved, and never again. The story is written once per new latest
// game and reused until the next game is logged.

import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';

import '../insights/local_insight_inputs.dart';
import '../insights/ondevice_insight_engine.dart';
import '../ondevice_prompts.dart' show kOnDevicePromptVersion;

class LocalInsights {
  LocalInsights(
    this._open,
    this._engine, {
    DateTime Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? const Uuid().v4;

  final Future<Database> Function() _open;
  final OnDeviceInsightEngine _engine;
  final DateTime Function() _clock;
  final String Function() _newId;

  /// Writes the note for the game behind [statsId]. True when a note (or the
  /// below-threshold placeholder) was stored, so the caller can refresh the
  /// screens. False when there was nothing to do or nothing could be written.
  Future<bool> writeGameInsight(String statsId) async {
    final db = await _open();
    final stats = await _one(db, 'player_game_stats', 'id = ?', [statsId]);
    // Already has one: written once, never regenerated.
    if (stats == null || stats['game_insights'] != null) return false;
    final player = await _one(db, 'players', 'id = ?', [stats['player_id']]);
    if (player == null) return false;

    final now = _clock();
    final input = gameInsightInputFromRows(
      stats: stats,
      player: player,
      now: now,
    );
    final insight = await _engine.gameInsight(
      input,
      seed: '${stats['game_id']}',
      now: now,
    );
    if (insight == null) return false;

    // Only fill an empty column: a second save of the same game while the
    // model was running must not be overwritten, nor overwrite.
    final changed = await db.update(
      'player_game_stats',
      {'game_insights': jsonEncode(insight)},
      where: 'id = ? AND game_insights IS NULL',
      whereArgs: [statsId],
    );
    return changed > 0;
  }

  /// The player story response in the shape generate-player-insight returns:
  /// `{insight, cached, games_until_unlock}`. Null when the story could not be
  /// written; the Development tab then shows its error state, as it does when
  /// the Edge Function fails today.
  Future<Map<String, Object?>?> playerStory(String playerId) async {
    final db = await _open();
    final player = await _one(db, 'players', 'id = ?', [playerId]);
    if (player == null) return null;
    final now = _clock();
    final ageBand = ageBandLabel(player['birth_date'] as String?, now);

    final gamesLogged =
        (await db.rawQuery(
              'SELECT COUNT(*) AS n FROM player_game_stats WHERE player_id = ?',
              [playerId],
            )).first['n']
            as int;
    if (gamesLogged < kStoryMinGames) {
      return {
        'insight': storyBelowThresholdInsight(
          ageBand: ageBand,
          gamesLogged: gamesLogged,
          now: now,
          promptVersion: kOnDevicePromptVersion,
        ),
        'cached': false,
        'games_until_unlock': kStoryMinGames - gamesLogged,
      };
    }

    final snapshots = await db.query(
      'player_trend_snapshots',
      where: 'player_id = ?',
      whereArgs: [playerId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (snapshots.isEmpty) return null;
    final snapshot = snapshots.first;
    final latestGameId = snapshot['as_of_game_id'] as String;

    final cached = await _one(
      db,
      'player_development_insights',
      'player_id = ? AND generated_at_game_id = ? AND insight_json IS NOT NULL',
      [playerId, latestGameId],
    );
    if (cached != null) {
      return {
        'insight': jsonDecode(cached['insight_json'] as String),
        'cached': true,
        'games_until_unlock': null,
      };
    }

    final insight = await _engine.playerStory(
      playerInsightInputFromRows(
        player: player,
        snapshot: snapshot,
        totalGames: gamesLogged,
        now: now,
      ),
      seed: playerId,
      now: now,
    );
    if (insight == null) return null;

    // UNIQUE (player_id, generated_at_game_id): if another call stored a story
    // for this game first, keep that one and return it. A row with no story in
    // it (a server claim row brought down by the copy) is filled instead.
    final row = {
      'games_included_count': kStoryMinGames,
      'insight_json': jsonEncode(insight),
      'model': insight['model'],
      'prompt_version': kOnDevicePromptVersion,
    };
    await db.insert('player_development_insights', {
      'id': _newId(),
      'player_id': playerId,
      'generated_at_game_id': latestGameId,
      ...row,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.update(
      'player_development_insights',
      row,
      where:
          'player_id = ? AND generated_at_game_id = ? AND insight_json IS NULL',
      whereArgs: [playerId, latestGameId],
    );
    final stored = await _one(
      db,
      'player_development_insights',
      'player_id = ? AND generated_at_game_id = ?',
      [playerId, latestGameId],
    );
    return {
      'insight': jsonDecode(stored!['insight_json'] as String),
      'cached': false,
      'games_until_unlock': null,
    };
  }

  Future<Map<String, Object?>?> _one(
    Database db,
    String table,
    String where,
    List<Object?> args,
  ) async {
    final rows = await db.query(table, where: where, whereArgs: args, limit: 1);
    return rows.isEmpty ? null : rows.first;
  }
}
