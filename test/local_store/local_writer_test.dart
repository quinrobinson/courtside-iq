// Local writer - local-first LF9 (PR 4)
//
// Saves through LocalWriter and reads back through the same code the screens
// use (LocalRowSource and the repositories), on a real SQLite. Covers the
// three jobs Supabase did after a save without being asked: box score from
// taps, the 5-game trend snapshot, and the free limits.

import 'package:courtside_i_q/courtside_iq/game_sync/game_upload_steps.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_row_source.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_writer.dart';
import 'package:courtside_i_q/courtside_iq/local_store/row_source.dart';
import 'package:courtside_i_q/courtside_iq/player_gating.dart';
import 'package:courtside_i_q/courtside_iq/trend_snapshot.dart';
import 'package:courtside_i_q/features/games/games_repository.dart';
import 'package:courtside_i_q/features/players/teams_events_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late LocalRowSource source;
  bool? premium;
  var ids = 0;

  LocalWriter writer() => LocalWriter(
    () async => db,
    isPremium: () async => premium,
    newId: () => 'id${++ids}',
  );

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: localOpenOptions(),
    );
    source = LocalRowSource(() async => db);
    premium = true;
    ids = 0;
  });
  tearDown(() => db.close());

  Future<int> count(String table) async =>
      firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table'))!;

  /// A game as save_game.dart builds it for Supabase: user_id included,
  /// timestamps as UTC ISO strings, game_live a bool.
  Future<void> saveGame(
    String playerId,
    String gameId, {
    required DateTime at,
    int points = 10,
    int fgAttempt = 8,
    int assist = 2,
    int turnover = 1,
    List<(String type, String status)> taps = const [],
  }) {
    return writer().saveGame(
      gameRow: {
        'id': gameId,
        'user_id': 'someone',
        'player_id': playerId,
        'opponent_team': 'Opponent $gameId',
        'game_live': false,
        'created_at': at.toIso8601String(),
        'started_at': at.toIso8601String(),
        'ended_at': at.add(const Duration(hours: 1)).toIso8601String(),
      },
      statsRow: {
        'id': 's_$gameId',
        'game_id': gameId,
        'player_id': playerId,
        'points': points,
        'fg_attempt': fgAttempt,
        'assist': assist,
        'turnover': turnover,
      },
      eventRows: [
        for (final (i, (type, status)) in taps.indexed)
          {
            'id': 'e_${gameId}_$i',
            'game_id': gameId,
            'player_id': playerId,
            'event_type': type,
            'sequence_no': i + 1,
            'recorded_at': at.add(Duration(minutes: i)).toIso8601String(),
            'elapsed_ms': i * 60000,
            'source': 'parent_tap',
            'status': status,
          },
      ],
    );
  }

  Future<String> addMaya() => writer().addPlayer(
    firstName: 'Maya',
    lastName: 'Lee',
    position: 'Guard',
    birthDate: '2014-05-01',
  );

  group('players', () {
    test('addPlayer saves the player and returns the new id', () async {
      final id = await addMaya();
      expect(id, 'id1');
      final row = await source.selectOne(
        const RowQuery(
          'players',
          'first_name, last_name, player_position, birth_date',
        ),
      );
      expect(row, {
        'first_name': 'Maya',
        'last_name': 'Lee',
        'player_position': 'Guard',
        'birth_date': '2014-05-01',
      });
    });

    test('a free parent is held to $kFreePlayerLimit player', () async {
      premium = false;
      await addMaya();
      await expectLater(
        writer().addPlayer(firstName: 'Theo', position: 'Center'),
        throwsA(isA<PlayerLimitRefusal>()),
      );
      expect(await count('players'), kFreePlayerLimit);
    });

    test('premium is held to $kPremiumPlayerLimit players', () async {
      for (var i = 0; i < kPremiumPlayerLimit; i++) {
        await writer().addPlayer(firstName: 'P$i', position: 'Guard');
      }
      await expectLater(
        writer().addPlayer(firstName: 'One more', position: 'Guard'),
        throwsA(isA<PlayerLimitRefusal>()),
      );
    });

    test('unknown premium status allows the save (fail open)', () async {
      premium = null;
      for (var i = 0; i < kPremiumPlayerLimit + 1; i++) {
        await writer().addPlayer(firstName: 'P$i', position: 'Guard');
      }
      expect(await count('players'), kPremiumPlayerLimit + 1);
    });

    test('updatePlayer changes and clears columns', () async {
      final id = await addMaya();
      await writer().updatePlayer(id, {
        'first_name': 'Maya Rose',
        'last_name': null,
        'player_profile_pic': 'local-photo:players/$id/a.jpg',
      });
      final row = await source.selectOne(
        RowQuery(
          'players',
          'first_name, last_name, player_profile_pic',
          eq: {'id': id},
        ),
      );
      expect(row, {
        'first_name': 'Maya Rose',
        'last_name': null,
        'player_profile_pic': 'local-photo:players/$id/a.jpg',
      });
    });

    test('updatePlayer refuses a column a screen may not change', () async {
      final id = await addMaya();
      expect(
        () => writer().updatePlayer(id, {'id': 'other'}),
        throwsArgumentError,
      );
      expect(
        () => writer().updatePlayer(id, {'created_at': 'x'}),
        throwsArgumentError,
      );
    });

    test('deletePlayer removes everything that belongs to them', () async {
      final id = await addMaya();
      for (var i = 1; i <= 5; i++) {
        await saveGame(
          id,
          'g$i',
          at: DateTime.utc(2026, 3, i),
          taps: [('two_made', 'confirmed')],
        );
      }
      await writer().addTeam(id, 'Comets');
      await writer().addTournament(id, 'Spring Classic', 'Short-Term');
      expect(await count('player_trend_snapshots'), 1);

      await writer().deletePlayer(id);
      for (final t in [
        'players',
        'games',
        'player_game_stats',
        'stat_events',
        'player_teams',
        'game_events',
        'player_trend_snapshots',
      ]) {
        expect(await count(t), 0, reason: t);
      }
    });
  });

  group('teams and tournaments', () {
    test('add and remove, read back through the repository', () async {
      final id = await addMaya();
      final teamId = await writer().addTeam(id, 'Lakers');
      await writer().addTeam(id, 'Comets');
      await writer().addTournament(id, 'AAU Season', 'Long-Term');

      final repo = TeamsEventsRepository(source: source);
      expect((await repo.loadTeams(id)).map((t) => t.name), [
        'Comets',
        'Lakers',
      ]);
      expect((await repo.loadEvents(id)).single.name, 'AAU Season');

      await writer().removeTeam(teamId);
      expect((await repo.loadTeams(id)).map((t) => t.name), ['Comets']);
    });
  });

  group('saveGame', () {
    test('the taps decide the box score, voided taps excluded', () async {
      final id = await addMaya();
      // The client says 99 points; the taps say 2 + 3 = 5 (a voided three
      // does not count) and one assist.
      await saveGame(
        id,
        'g1',
        at: DateTime.utc(2026, 3, 1),
        points: 99,
        taps: [
          ('two_made', 'confirmed'),
          ('three_made', 'confirmed'),
          ('three_made', 'voided'),
          ('assist', 'confirmed'),
          ('two_missed', 'confirmed'),
        ],
      );
      final row = await source.selectOne(
        const RowQuery(
          'player_game_stats',
          'points, two_made, two_attempt, three_made, fg_attempt, assist',
        ),
      );
      expect(row, {
        'points': 5,
        'two_made': 1,
        'two_attempt': 2,
        'three_made': 1,
        'fg_attempt': 3,
        'assist': 1,
      });
      expect(await count('stat_events'), 5);
    });

    test('a game with no taps keeps the totals it was given', () async {
      final id = await addMaya();
      await saveGame(id, 'g1', at: DateTime.utc(2026, 3, 1), points: 12);
      final row = await source.selectOne(
        const RowQuery('player_game_stats', 'points, assist'),
      );
      expect(row, {'points': 12, 'assist': 2});
    });

    test(
      'stores what the screens read: no user_id, one timestamp format',
      () async {
        final id = await addMaya();
        await saveGame(id, 'g1', at: DateTime.utc(2026, 3, 1, 18, 30));
        final raw = (await db.query('games')).single;
        expect(raw.containsKey('user_id'), isFalse);
        expect(raw['created_at'], '2026-03-01T18:30:00.000Z');
        expect(raw['game_live'], 0);

        final games = await GamesRepository(source: source).load();
        expect(games.games.single.gameId, 'g1');
        expect(games.games.single.isLive, isFalse);
        expect(games.games.single.playedAt, DateTime.utc(2026, 3, 1, 18, 30));
      },
    );

    test(
      'saving the same game twice changes nothing (queue retries)',
      () async {
        final id = await addMaya();
        for (var i = 1; i <= 5; i++) {
          await saveGame(
            id,
            'g$i',
            at: DateTime.utc(2026, 3, i),
            taps: [('two_made', 'confirmed')],
          );
        }
        final snapshotBefore = await db.query('player_trend_snapshots');
        await saveGame(
          id,
          'g5',
          at: DateTime.utc(2026, 3, 5),
          taps: [('two_made', 'confirmed')],
        );

        expect(await count('games'), 5);
        expect(await count('player_game_stats'), 5);
        expect(await count('stat_events'), 5);
        expect(await db.query('player_trend_snapshots'), snapshotBefore);
      },
    );

    test(
      'a free parent\'s ${kFreeGameLimit + 1}th game is refused, intact',
      () async {
        premium = false;
        final id = await addMaya();
        for (var i = 1; i <= kFreeGameLimit; i++) {
          await saveGame(id, 'g$i', at: DateTime.utc(2026, 3, i));
        }
        await expectLater(
          saveGame(
            id,
            'g99',
            at: DateTime.utc(2026, 3, 9),
            taps: [('assist', 'confirmed')],
          ),
          throwsA(isA<GameLimitRefusal>()),
        );
        // Nothing of the refused game was written.
        expect(await count('games'), kFreeGameLimit);
        expect(await count('stat_events'), 0);

        // Re-saving a game already on the phone is not a new game.
        await saveGame(id, 'g1', at: DateTime.utc(2026, 3, 1));
      },
    );

    test('a broken game row saves nothing at all', () async {
      final id = await addMaya();
      await expectLater(
        writer().saveGame(
          gameRow: {'id': 'g1', 'player_id': id},
          statsRow: {'id': 's1', 'game_id': 'g1', 'player_id': id},
          eventRows: [
            {
              'id': 'e1',
              'game_id': 'g1',
              'player_id': id,
              'event_type': 'not_a_stat',
              'sequence_no': 1,
            },
          ],
        ),
        throwsA(anything),
      );
      expect(await count('games'), 0);
      expect(await count('player_game_stats'), 0);
    });
  });

  group('trend snapshots', () {
    Future<List<Map<String, Object?>>> snapshots() => db.query(
      'player_trend_snapshots',
      orderBy: 'created_at, as_of_game_id',
    );

    test('appear from the 5th game on, matching the shared math', () async {
      final id = await addMaya();
      final saved = <SnapshotGame>[];
      for (var i = 1; i <= 6; i++) {
        final at = DateTime.utc(2026, 3, i, 18);
        await saveGame(
          id,
          'g$i',
          at: at,
          points: 6 + i,
          fgAttempt: 6,
          assist: i,
          turnover: 1,
        );
        saved.add(
          SnapshotGame(
            gameId: 'g$i',
            createdAt: at,
            points: 6 + i,
            fgAttempt: 6,
            assist: i,
            turnover: 1,
          ),
        );
      }

      final rows = await snapshots();
      expect(rows.map((r) => r['as_of_game_id']), ['g5', 'g6']);

      final first = computeTrendSnapshot(
        games: saved,
        asOfGameId: 'g5',
        birthDate: DateTime.utc(2014, 5, 1),
        priorRollingPpsa: null,
      )!;
      final second = computeTrendSnapshot(
        games: saved,
        asOfGameId: 'g6',
        birthDate: DateTime.utc(2014, 5, 1),
        priorRollingPpsa: first.rollingPpsa,
      )!;
      for (final (row, want) in [(rows[0], first), (rows[1], second)]) {
        final w = want.toRow();
        for (final k in w.keys) {
          expect(row[k], w[k], reason: '${row['as_of_game_id']} $k');
        }
      }
      expect(rows[1]['trend_direction_ppsa'], 'improving');
    });

    test('a changed box score refreshes that game\'s snapshot', () async {
      final id = await addMaya();
      for (var i = 1; i <= 5; i++) {
        await saveGame(id, 'g$i', at: DateTime.utc(2026, 3, i), points: 10);
      }
      final before = (await snapshots()).single['rolling_points_per_game'];
      await saveGame(id, 'g5', at: DateTime.utc(2026, 3, 5), points: 30);
      final after = await snapshots();
      expect(after, hasLength(1));
      expect(before, 10.0);
      expect(after.single['rolling_points_per_game'], 14.0);
    });

    test('deleting a game removes its snapshot and leaves the rest', () async {
      final id = await addMaya();
      for (var i = 1; i <= 6; i++) {
        await saveGame(id, 'g$i', at: DateTime.utc(2026, 3, i));
      }
      await writer().deleteGame('g6');
      expect(await count('games'), 5);
      expect(await count('player_game_stats'), 5);
      expect((await snapshots()).map((r) => r['as_of_game_id']), ['g5']);
    });
  });
}
