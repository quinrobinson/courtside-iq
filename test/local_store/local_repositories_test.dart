// Repositories over the phone's database - local-first LF9
//
// Runs the six data files the screens use (Players, Today, Games, Game
// Detail, Teams and Tournaments) against a real on-device database, through
// their public load methods, unchanged. If these pass, a screen showing what
// a repository returns shows the same thing whichever source answered.

import 'package:courtside_i_q/courtside_iq/event_types.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_row_source.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/metrics_config.dart';
import 'package:courtside_i_q/features/games/game_detail_repository.dart';
import 'package:courtside_i_q/features/games/games_repository.dart';
import 'package:courtside_i_q/features/home/today_repository.dart';
import 'package:courtside_i_q/features/players/players_repository.dart';
import 'package:courtside_i_q/features/players/teams_events_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late LocalRowSource source;

  /// Maya: 12 years old, six games (the newest live, the oldest with an
  /// insight and play-by-play), two teams, two tournaments and a player-level
  /// headline. Theo: no birth date, no games.
  Future<void> seed() async {
    final now = DateTime.now().toUtc();
    final birth = DateTime.utc(now.year - 12, 1, 1);
    await db.insert('players', {
      'id': 'maya',
      'first_name': 'Maya',
      'last_name': 'Lee',
      'player_position': 'Guard',
      'birth_date': '${birth.year}-01-01',
      'player_profile_pic': 'maya.jpg',
    });
    await db.insert('players', {
      'id': 'theo',
      'first_name': 'Theo',
      'player_position': 'Center',
    });

    for (var i = 1; i <= 6; i++) {
      await db.insert('games', {
        'id': 'g$i',
        'player_id': 'maya',
        'created_at': toStoredTimestamp(DateTime.utc(2026, 3, i, 18)),
        'opponent_team': 'Opponent $i',
        'event_name': i == 1 ? 'Spring Classic' : null,
        'game_live': i == 6 ? 1 : 0,
      });
      await db.insert('player_game_stats', {
        'id': 's$i',
        'game_id': 'g$i',
        'player_id': 'maya',
        'points': 8 + i,
        'fg_made': 4,
        'fg_attempt': 8,
        'two_made': 3,
        'three_made': 1,
        'three_attempt': 3,
        'ft_made': 1,
        'ft_attempt': 2,
        'off_reb': 1,
        'def_reb': 3,
        'assist': 3,
        'steal': 2,
        'block': 1,
        'turnover': 1,
        'game_insights': i == 1
            ? '{"text":"Strong finish","highlight_metric":"ppsa",'
                  '"tier_context":"good"}'
            : null,
      });
    }
    for (final (seq, type, status) in [
      (1, 'two_made', 'confirmed'),
      (2, 'assist', 'voided'),
      (3, 'steal', 'confirmed'),
    ]) {
      await db.insert('stat_events', {
        'id': 'e$seq',
        'game_id': 'g1',
        'player_id': 'maya',
        'event_type': type,
        'sequence_no': seq,
        'status': status,
        'recorded_at': toStoredTimestamp(DateTime.utc(2026, 3, 1, 18, seq)),
      });
    }

    await db.insert('player_teams', {
      'player_id': 'maya',
      'team_name': 'Lakers',
    });
    await db.insert('player_teams', {
      'player_id': 'maya',
      'team_name': 'Comets',
    });
    await db.insert('player_teams', {'player_id': 'theo', 'team_name': 'Owls'});
    await db.insert('game_events', {
      'player_id': 'maya',
      'event_name': 'Spring Classic',
      'event_type': 'Short-Term',
    });
    await db.insert('game_events', {
      'player_id': 'maya',
      'event_name': 'AAU Season',
      'event_type': 'Long-Term',
    });

    await db.insert('player_development_insights', {
      'id': 'old',
      'player_id': 'maya',
      'generated_at_game_id': 'g4',
      'games_included_count': 4,
      'insight_json': '{"headline":"Older headline"}',
      'model': 'm',
      'prompt_version': 'v',
      'created_at': toStoredTimestamp(DateTime.utc(2026, 3, 4)),
    });
    await db.insert('player_development_insights', {
      'id': 'new',
      'player_id': 'maya',
      'generated_at_game_id': 'g5',
      'games_included_count': 5,
      'insight_json': '{"headline":"Maya is sharing the ball more"}',
      'model': 'm',
      'prompt_version': 'v',
      'created_at': toStoredTimestamp(DateTime.utc(2026, 3, 5)),
    });
  }

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: localOpenOptions(),
    );
    source = LocalRowSource(() async => db);
    await seed();
  });
  tearDown(() => db.close());

  group('PlayersRepository', () {
    test('load lists both players, the one with games first', () async {
      final players = await PlayersRepository(source: source).load();
      expect(players.map((p) => p.playerId), ['maya', 'theo']);
      final maya = players.first;
      expect(maya.firstName, 'Maya');
      expect(maya.lastName, 'Lee');
      expect(maya.profilePic, 'maya.jpg');
      expect(maya.ageBand, '11U-13U');
      expect(maya.totalGames, 6);
      expect(players.last.ageBand, isNull);
    });

    test('loadGameRows returns one row per game, newest first', () async {
      final rows = await PlayersRepository(source: source).loadGameRows('maya');
      expect(rows.map((r) => r.points), [14, 13, 12, 11, 10, 9]);
      expect(rows.first.fgAttempt, 8);
      expect(rows.first.threeMade, 1);
    });

    test('loadGames carries opponent, tournament and the insight', () async {
      final games = await PlayersRepository(source: source).loadGames('maya');
      expect(games.map((g) => g.gameId), ['g6', 'g5', 'g4', 'g3', 'g2', 'g1']);
      final oldest = games.last;
      expect(oldest.opponent, 'Opponent 1');
      expect(oldest.eventName, 'Spring Classic');
      expect(oldest.rebounds, 4);
      expect(oldest.insight?.text, 'Strong finish');
      expect(oldest.playedAt, DateTime.utc(2026, 3, 1, 18));
      expect(games.first.insight, isNull);
      expect(
        await PlayersRepository(source: source).loadGames('theo'),
        isEmpty,
      );
    });
  });

  group('GamesRepository', () {
    test('load builds the roster and marks the live game', () async {
      final local = await GamesRepository(source: source).load();
      expect(
        local.roster.map((r) => r.playerId),
        unorderedEquals(['maya', 'theo']),
      );
      expect(local.games.map((g) => g.gameId), [
        'g6',
        'g5',
        'g4',
        'g3',
        'g2',
        'g1',
      ]);
      expect(local.games.first.isLive, isTrue);
      expect(local.games.skip(1).any((g) => g.isLive), isFalse);
      expect(local.games.first.playerName, 'Maya');
      expect(local.games.first.playerPhotoUrl, 'maya.jpg');
      expect(local.games.first.ageBand, AgeBand.u13);
      expect(local.games.last.insight?.highlightMetric, 'ppsa');
    });
  });

  group('GameDetailRepository', () {
    test(
      'load returns the box score, band, insight and play-by-play',
      () async {
        final g = await GameDetailRepository(source: source).load('g1');
        expect(g, isNotNull);
        g!;
        expect(g.playerId, 'maya');
        expect(g.playerName, 'Maya');
        expect(g.opponent, 'Opponent 1');
        expect(g.eventName, 'Spring Classic');
        expect(g.ageBand, AgeBand.u13);
        expect(g.points, 9);
        expect(g.fgMade, 4);
        expect(g.twoMade, 3);
        expect(g.ftAttempt, 2);
        expect(g.insight?.text, 'Strong finish');
        expect(g.events.map((e) => e.sequenceNo), [1, 2, 3]);
      },
    );

    test('an unknown game is null, not a crash', () async {
      expect(await GameDetailRepository(source: source).load('nope'), isNull);
      expect(await GameDetailRepository(source: source).load(''), isNull);
    });
  });

  group('TodayRepository', () {
    test(
      'load counts players, feeds the 5 newest games, adds the headline',
      () async {
        final today = await TodayRepository(source: source).load();
        expect(today.playerCount, 2);
        expect(today.hasNoPlayers, isFalse);
        expect(today.recentGames.map((g) => g.gameId), [
          'g6',
          'g5',
          'g4',
          'g3',
          'g2',
        ]);
        expect(today.recentGames.first.playerName, 'Maya Lee');

        // Maya has the 5 games a Growth IQ needs; Theo has none.
        expect(today.headerPlayers.map((p) => p.playerId), ['maya']);
        expect(
          today.headerPlayers.single.headline,
          'Maya is sharing the ball more',
        );
      },
    );

    test('an empty phone reads as no players', () async {
      await db.delete('players');
      final today = await TodayRepository(source: source).load();
      expect(today.hasNoPlayers, isTrue);
      expect(today.recentGames, isEmpty);
    });
  });

  group('TeamsEventsRepository', () {
    test('teams are the player\'s own, sorted by name', () async {
      final teams = await TeamsEventsRepository(
        source: source,
      ).loadTeams('maya');
      expect(teams.map((t) => t.name), ['Comets', 'Lakers']);
    });

    test('tournaments keep their type', () async {
      final events = await TeamsEventsRepository(
        source: source,
      ).loadEvents('maya');
      expect(events.map((e) => (e.name, e.type)), [
        ('AAU Season', EventType.season),
        ('Spring Classic', EventType.tournament),
      ]);
    });
  });
}
