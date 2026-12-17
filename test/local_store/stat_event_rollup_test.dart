// Stat event rollup - local-first LF8
//
// Parity: every game with play-by-play on the TEST project, replayed through
// the Dart rollup, must give the box score Supabase derived from it.

import 'dart:convert';
import 'dart:io';

import 'package:courtside_i_q/courtside_iq/stat_event_rollup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parity with Supabase (TEST project games)', () {
    final fixture = jsonDecode(
      File('test/fixtures/lf8_stat_event_rollup.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final games = (fixture['games'] as List).cast<Map<String, dynamic>>();

    test('the fixture holds all 9 games and 133 events', () {
      expect(games, hasLength(9));
      expect(
        games.fold<int>(0, (s, g) => s + (g['events'] as List).length),
        133,
      );
    });

    for (final g in games) {
      test('game ${g['game']}', () {
        final events = [
          for (final e in (g['events'] as List).cast<Map<String, dynamic>>())
            RollupEvent(
              eventType: e['type'] as String,
              status: e['status'] as String,
              merged: e['merged'] as bool,
            ),
        ];
        expect(rollupStatEvents(events),
            Map<String, int>.from(g['stats'] as Map));
      });
    }
  });

  group('rules', () {
    test('field goals are twos and threes, never free throws', () {
      final r = rollupStatEvents(const [
        RollupEvent(eventType: 'ft_made'),
        RollupEvent(eventType: 'ft_missed'),
        RollupEvent(eventType: 'two_made'),
        RollupEvent(eventType: 'three_missed'),
      ]);
      expect(r['fg_made'], 1);
      expect(r['fg_attempt'], 2);
      expect(r['ft_attempt'], 2);
      expect(r['points'], 3);
    });

    test('only confirmed, unmerged taps count', () {
      final r = rollupStatEvents(const [
        RollupEvent(eventType: 'steal'),
        RollupEvent(eventType: 'steal', status: 'voided'),
        RollupEvent(eventType: 'steal', status: 'suggested'),
        RollupEvent(eventType: 'steal', status: 'dismissed'),
        RollupEvent(eventType: 'steal', merged: true),
      ]);
      expect(r['steal'], 1);
    });

    test('returns all 17 columns, zero when absent', () {
      final r = rollupStatEvents(const []);
      expect(r.keys, kDerivedStatColumns);
      expect(r.values.every((v) => v == 0), isTrue);
    });

    test('reads a local database row', () {
      final e = RollupEvent.fromRow(
          {'event_type': 'block', 'status': 'voided', 'merged_into': 'x'});
      expect(e.eventType, 'block');
      expect(e.status, 'voided');
      expect(e.merged, isTrue);
    });
  });

  group('deriveStatsRow', () {
    final stored = <String, Object?>{
      'id': 's1',
      'game_id': 'g1',
      'points': 11,
      'assist': 4,
      'game_insights': '{"text":"kept"}',
    };

    test('a game with no events keeps its stored totals', () {
      expect(deriveStatsRow(stored, const []), same(stored));
    });

    test('a game with events takes their totals and keeps everything else',
        () {
      final row = deriveStatsRow(
          stored, const [RollupEvent(eventType: 'three_made')]);
      expect(row['points'], 3);
      expect(row['assist'], 0);
      expect(row['id'], 's1');
      expect(row['game_insights'], '{"text":"kept"}');
    });

    test('a game whose every tap was taken back has zero totals', () {
      final row = deriveStatsRow(stored,
          const [RollupEvent(eventType: 'three_made', status: 'voided')]);
      expect(row['points'], 0);
    });
  });

  test('derivedStatsChanged looks only at the 17 box-score fields', () {
    final a = {'points': 2, 'game_insights': 'x'};
    expect(derivedStatsChanged(a, {'points': 2, 'game_insights': 'y'}),
        isFalse);
    expect(derivedStatsChanged(a, {'points': 3, 'game_insights': 'x'}),
        isTrue);
  });
}
