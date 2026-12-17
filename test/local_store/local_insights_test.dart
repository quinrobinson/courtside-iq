// On-device insights stored on the phone (LF13), on a real SQLite database
// with a fake model: notes written once per game, the story once per new
// latest game, and nothing stored when the model gives nothing.

import 'dart:convert';

import 'package:courtside_i_q/courtside_iq/insights/local_insight_inputs.dart';
import 'package:courtside_i_q/courtside_iq/insights/ondevice_insight_engine.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_insights.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final gameReply = jsonEncode({
  'text':
      'Maya put up 10 points on 8 shots and kept looking for good chances. '
      'That confidence is worth building on.',
  'summary': 'Ten points and growing',
});

final storyReply = jsonEncode({
  'whats_working': 'Maya has kept competing hard across the last 5 games.',
  'needs_development': 'The next layer is playmaking: reading when to pass.',
  'growth_edge': 'After a rebound, watch where Maya looks first.',
});

void main() {
  sqfliteFfiInit();
  late Database db;
  var ids = 0;
  var available = true;
  var calls = 0;
  late List<String> replies;

  final engine = OnDeviceInsightEngine(
    isAvailable: () async => available,
    generate: ({required system, required prompt, required shape}) async {
      calls++;
      return replies.isEmpty
          ? (shape == 'gameOd' ? gameReply : storyReply)
          : replies.removeAt(0);
    },
  );
  final now = DateTime.utc(2026, 12, 17, 18);
  LocalInsights insights() => LocalInsights(
    () async => db,
    engine,
    clock: () => now,
    newId: () => 'i${++ids}',
  );
  LocalWriter writer() => LocalWriter(
    () async => db,
    isPremium: () async => true,
    newId: () => 'id${++ids}',
  );

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: localOpenOptions(),
    );
    ids = 0;
    calls = 0;
    available = true;
    replies = [];
  });
  tearDown(() => db.close());

  Future<String> addMaya() => writer().addPlayer(
    firstName: 'Maya',
    position: 'Guard',
    birthDate: '2014-06-01',
  );

  Future<void> saveGame(String playerId, String gameId, int n, {int fga = 8}) =>
      writer().saveGame(
        gameRow: {
          'id': gameId,
          'player_id': playerId,
          'opponent_team': 'Opponent $gameId',
          'game_live': false,
          'created_at': now.add(Duration(days: n)).toIso8601String(),
        },
        statsRow: {
          'id': 's_$gameId',
          'game_id': gameId,
          'player_id': playerId,
          'points': 10,
          'fg_attempt': fga,
          'assist': 2,
          'turnover': 1,
        },
      );

  Future<Map<String, Object?>?> storedNote(String gameId) async {
    final row = (await db.query(
      'player_game_stats',
      where: 'game_id = ?',
      whereArgs: [gameId],
    )).single;
    final raw = row['game_insights'] as String?;
    return raw == null ? null : jsonDecode(raw) as Map<String, Object?>;
  }

  group('per-game note', () {
    test('is written once, into the game_insights column', () async {
      final maya = await addMaya();
      await saveGame(maya, 'g1', 1);

      expect(await insights().writeGameInsight('s_g1'), isTrue);
      final note = (await storedNote('g1'))!;
      expect(note['model'], kAppleFoundationModel);
      expect(note['text'], startsWith('Maya put up 10 points'));
      expect(note['age_band'], '11U-13U');

      // A second call (a re-save, a retried queue flush) changes nothing.
      expect(await insights().writeGameInsight('s_g1'), isFalse);
      expect(calls, 1);
    });

    test('re-saving the game keeps its note', () async {
      final maya = await addMaya();
      await saveGame(maya, 'g1', 1);
      await insights().writeGameInsight('s_g1');
      await saveGame(maya, 'g1', 1);
      expect(
        (await storedNote('g1'))!['text'],
        startsWith('Maya put up 10 points'),
      );
    });

    test('no model on the phone: the template note is stored', () async {
      available = false;
      final maya = await addMaya();
      await saveGame(maya, 'g1', 1);
      expect(await insights().writeGameInsight('s_g1'), isTrue);
      final note = (await storedNote('g1'))!;
      expect(note['model'], 'template');
      expect(note['text'], contains('Maya'));
      expect(calls, 0);
    });

    test(
      'under the shot minimum the placeholder is stored, no model',
      () async {
        final maya = await addMaya();
        await saveGame(maya, 'g1', 1, fga: 2);
        expect(await insights().writeGameInsight('s_g1'), isTrue);
        expect((await storedNote('g1'))!['below_threshold'], true);
        expect(calls, 0);
      },
    );
  });

  group('player story', () {
    test('under 5 games: the unlock count, nothing stored', () async {
      final maya = await addMaya();
      for (var i = 1; i <= 3; i++) {
        await saveGame(maya, 'g$i', i);
      }
      final r = (await insights().playerStory(maya))!;
      expect(r['games_until_unlock'], 2);
      expect((r['insight'] as Map)['below_threshold'], true);
      expect(calls, 0);
      expect(await db.query('player_development_insights'), isEmpty);
    });

    test('written once per latest game, then reused', () async {
      final maya = await addMaya();
      for (var i = 1; i <= 5; i++) {
        await saveGame(maya, 'g$i', i);
      }
      final first = (await insights().playerStory(maya))!;
      expect(first['cached'], false);
      expect((first['insight'] as Map)['whats_working'], contains('competing'));
      expect(calls, 1);

      final again = (await insights().playerStory(maya))!;
      expect(again['cached'], true);
      expect(calls, 1);

      // A new game makes the old story stale: a new one is written.
      await saveGame(maya, 'g6', 6);
      final after = (await insights().playerStory(maya))!;
      expect(after['cached'], false);
      expect(calls, 2);
      expect(await db.query('player_development_insights'), hasLength(2));
    });

    test('no model on the phone: the template story is stored', () async {
      final maya = await addMaya();
      for (var i = 1; i <= 5; i++) {
        await saveGame(maya, 'g$i', i);
      }
      available = false;
      final r = (await insights().playerStory(maya))!;
      expect((r['insight'] as Map)['model'], 'template');
      expect(await db.query('player_development_insights'), hasLength(1));
    });
  });

  group('age band', () {
    test('matches getAgeBand, birthday included', () {
      final at = DateTime.utc(2026, 12, 17);
      expect(ageBandLabel(null, at), isNull);
      expect(ageBandLabel('2016-12-17', at), '8U-10U'); // 10 today
      expect(ageBandLabel('2015-12-18', at), '8U-10U'); // 10, 11 tomorrow
      expect(ageBandLabel('2015-12-17', at), '11U-13U'); // 11 today
      expect(ageBandLabel('2012-12-18', at), '11U-13U'); // 13
      expect(ageBandLabel('2012-12-17', at), '14U-18U'); // 14 today
    });
  });
}
