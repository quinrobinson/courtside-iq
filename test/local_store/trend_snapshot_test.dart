// Rolling 5-game trend snapshot - local-first LF8
//
// Parity: one real player's games from the TEST project, replayed in the order
// they were logged, must reproduce every snapshot Supabase stored for them.

import 'dart:convert';
import 'dart:io';

import 'package:courtside_i_q/courtside_iq/metrics_config.dart';
import 'package:courtside_i_q/courtside_iq/trend_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

SnapshotGame _game(Map<String, dynamic> g) => SnapshotGame(
      gameId: g['id'] as String,
      createdAt: DateTime.parse(g['created_at'] as String),
      points: g['points'] as int,
      fgAttempt: g['fg_attempt'] as int,
      ftAttempt: g['ft_attempt'] as int,
      assist: g['assist'] as int,
      turnover: g['turnover'] as int,
      steal: g['steal'] as int,
      block: g['block'] as int,
      offReb: g['off_reb'] as int,
      defReb: g['def_reb'] as int,
    );

SnapshotGame _g(String id, int day,
        {int points = 0, int shots = 0, int ast = 0, int tov = 0}) =>
    SnapshotGame(
      gameId: id,
      createdAt: DateTime.utc(2026, 3, day),
      points: points,
      fgAttempt: shots,
      assist: ast,
      turnover: tov,
    );

void main() {
  group('parity with Supabase (TEST project player)', () {
    final fixture = jsonDecode(
      File('test/fixtures/lf8_trend_snapshots.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final games = [
      for (final g in (fixture['games'] as List).cast<Map<String, dynamic>>())
        _game(g),
    ];
    final birth = DateTime.parse(fixture['birth_date'] as String);
    final expected =
        (fixture['snapshots'] as List).cast<Map<String, dynamic>>();

    // Games logged before the 5th get no snapshot.
    for (final id in ['g1', 'g2', 'g3', 'g4']) {
      test('$id: no snapshot before 5 games', () {
        expect(
          computeTrendSnapshot(
              games: games,
              asOfGameId: id,
              birthDate: birth,
              priorRollingPpsa: null),
          isNull,
        );
      });
    }

    double? prior;
    for (final s in expected) {
      final asOf = s['as_of'] as String;
      final priorForThis = prior;
      prior = (s['rolling_ppsa'] as num?)?.toDouble();

      test('snapshot as of $asOf', () {
        final got = computeTrendSnapshot(
          games: games,
          asOfGameId: asOf,
          birthDate: birth,
          priorRollingPpsa: priorForThis,
        )!;
        void near(double? actual, String key) => expect(
              actual,
              closeTo((s[key] as num).toDouble(), 1e-9),
              reason: key,
            );
        near(got.rollingPpsa, 'rolling_ppsa');
        near(got.rollingAstTovRatio, 'rolling_ast_tov_ratio');
        near(got.rollingAssistsPerGame, 'rolling_assists_per_game');
        near(got.rollingDisruptScore, 'rolling_disrupt_score');
        near(got.rollingPointsPerGame, 'rolling_points_per_game');
        expect(got.ppsaGamesAboveSolid, s['above_solid']);
        expect(got.ppsaGamesAboveGood, s['above_good']);
        expect(got.ppsaGamesAboveElite, s['above_elite']);

        // g5-g11 were written by a one-time backfill that gave all seven the
        // same created_at, so "the latest snapshot before this one" had no
        // single answer even on Supabase. Their arrows are not checked; every
        // snapshot written by a normal game save is.
        const backfilled = {'g6', 'g7', 'g8', 'g9', 'g10', 'g11'};
        if (!backfilled.contains(asOf)) {
          expect(got.trendDirectionPpsa, s['trend'], reason: 'trend');
        }
      });
    }
  });

  group('rules', () {
    final five = [
      _g('a', 1, points: 10, shots: 10, ast: 2, tov: 1),
      _g('b', 2, points: 6, shots: 4, ast: 1, tov: 1),
      _g('c', 3, points: 0, shots: 0),
      _g('d', 4, points: 8, shots: 5),
      _g('e', 5, points: 12, shots: 6, ast: 3),
    ];

    TrendSnapshotValues snap(List<SnapshotGame> games,
            {String asOf = 'e', DateTime? birth, double? prior}) =>
        computeTrendSnapshot(
            games: games,
            asOfGameId: asOf,
            birthDate: birth,
            priorRollingPpsa: prior)!;

    test('an unknown game gives no snapshot', () {
      expect(
        computeTrendSnapshot(
            games: five,
            asOfGameId: 'zzz',
            birthDate: null,
            priorRollingPpsa: null),
        isNull,
      );
    });

    test('rolling PPSA averages only games with enough shots', () {
      // a (1.0), d (1.6), e (2.0); b has 4 shots and c has none.
      expect(snap(five).rollingPpsa, closeTo((1.0 + 1.6 + 2.0) / 3, 1e-12));
    });

    test('no game with enough shots means no rolling PPSA, and a stable arrow',
        () {
      final few = [for (var i = 1; i <= 5; i++) _g('$i', i, points: 2, shots: 2)];
      final s = snap(few, asOf: '5', prior: 1.0);
      expect(s.rollingPpsa, isNull);
      expect(s.trendDirectionPpsa, 'stable');
    });

    test('AST/TOV is total over total, null without turnovers', () {
      expect(snap(five).rollingAstTovRatio, closeTo(6 / 2, 1e-12));
      final clean = [for (final g in five) _g(g.gameId, five.indexOf(g) + 1, ast: 1)];
      expect(snap(clean).rollingAstTovRatio, isNull);
    });

    test('tier counts include games under the shot minimum (kept from SQL)',
        () {
      // b: 4 shots, PPSA 1.5. Not in the rolling PPSA, but counted as Elite.
      final s = snap(five, birth: DateTime.utc(2015, 1, 1)); // age 11 -> u13
      // b (1.5), d (1.6), e (2.0) clear 1.15; a (1.0) does not. Without b,
      // which the rolling PPSA ignores, this would be 2.
      expect(s.ppsaGamesAboveElite, 3);
      expect(s.ppsaGamesAboveSolid, 4); // c took no shot
    });

    test('unknown age is scored in the 11U-13U band (kept from SQL)', () {
      final unknown = snap(five);
      final twelve = snap(five, birth: DateTime.utc(2014, 1, 1));
      expect(unknown.ppsaGamesAboveSolid, twelve.ppsaGamesAboveSolid);
      expect(unknown.ppsaGamesAboveElite, twelve.ppsaGamesAboveElite);
    });

    test('the window is the as-of game and the four logged before it', () {
      final six = [_g('z', 0, points: 100, shots: 5), ...five];
      expect(snap(six).rollingPointsPerGame, closeTo(36 / 5, 1e-12));
      // A game logged after the as-of game is never in its window.
      final later = [...five, _g('f', 9, points: 100, shots: 5)];
      expect(snap(later).rollingPointsPerGame, closeTo(36 / 5, 1e-12));
    });

    test('equal timestamps are broken the same way every time', () {
      final tied = [
        for (var i = 1; i <= 6; i++) _g('t$i', 1, points: i, shots: 5),
      ];
      final a = snap(tied, asOf: 't6');
      final b = snap(tied.reversed.toList(), asOf: 't6');
      expect(a.rollingPointsPerGame, b.rollingPointsPerGame);
    });
  });

  group('trendDirection', () {
    test('moves only past 0.05', () {
      expect(trendDirection(1.10, 1.00), 'improving');
      expect(trendDirection(1.04, 1.00), 'stable');
      expect(trendDirection(0.96, 1.00), 'stable');
      expect(trendDirection(0.90, 1.00), 'declining');
      expect(trendDirection(1.0, null), 'stable');
    });
  });

  group('ages, as Postgres age() counts them', () {
    test('a birthday counts from that day', () {
      final b = DateTime.utc(2014, 6, 15);
      expect(ageInYearsAt(b, DateTime.utc(2026, 6, 14, 23)), 11);
      expect(ageInYearsAt(b, DateTime.utc(2026, 6, 15)), 12);
    });

    test('bands: 10 and under, 11 to 13, older', () {
      expect(snapshotBandForAge(10), AgeBand.u10);
      expect(snapshotBandForAge(11), AgeBand.u13);
      expect(snapshotBandForAge(13), AgeBand.u13);
      expect(snapshotBandForAge(14), AgeBand.u18);
    });
  });

  test('toRow names every value column of player_trend_snapshots', () {
    final row = computeTrendSnapshot(
      games: [for (var i = 1; i <= 5; i++) _g('$i', i, points: 5, shots: 5)],
      asOfGameId: '5',
      birthDate: null,
      priorRollingPpsa: null,
    )!
        .toRow();
    expect(row.keys.toSet(), {
      'games_in_window',
      'rolling_ppsa',
      'rolling_ast_tov_ratio',
      'rolling_assists_per_game',
      'rolling_disrupt_score',
      'rolling_points_per_game',
      'ppsa_games_above_solid',
      'ppsa_games_above_good',
      'ppsa_games_above_elite',
      'trend_direction_ppsa',
    });
  });
}
