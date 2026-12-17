// Local row source - local-first LF9
//
// Proves the on-device reads come back shaped the way Supabase's do, so the
// data files' mapping code cannot tell which source answered: views total the
// same way, JSON comes back decoded, booleans come back as bool, sorting puts
// blanks last, and the reference lists come from the app itself.

import 'package:courtside_i_q/courtside_iq/local_store/local_row_source.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/local_store/row_source.dart';
import 'package:courtside_i_q/courtside_iq/reference_lists.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late LocalRowSource source;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: localOpenOptions(),
    );
    source = LocalRowSource(() async => db);
  });
  tearDown(() => db.close());

  String ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> player(
    String id,
    String first, {
    String? last,
    String? birth,
    String? pic,
  }) {
    return db.insert('players', {
      'id': id,
      'first_name': first,
      'last_name': last,
      'player_position': 'Guard',
      'birth_date': birth,
      'player_profile_pic': pic,
    });
  }

  Future<void> game(
    String id,
    String playerId,
    String createdAt, {
    String? opponent,
    bool live = false,
    int points = 0,
    String? insight,
  }) async {
    await db.insert('games', {
      'id': id,
      'player_id': playerId,
      'created_at': createdAt,
      'opponent_team': opponent,
      'game_live': live ? 1 : 0,
    });
    await db.insert('player_game_stats', {
      'id': 's_$id',
      'game_id': id,
      'player_id': playerId,
      'points': points,
      'def_reb': 2,
      'game_insights': insight,
    });
  }

  test('isLocal is true', () {
    expect(source.isLocal, isTrue);
  });

  group('player_profile_view', () {
    test('totals every game and counts games once', () async {
      await player('p1', 'Maya', last: 'Lee');
      await game('g1', 'p1', '2026-01-01T10:00:00.000Z', points: 10);
      await game('g2', 'p1', '2026-01-08T10:00:00.000Z', points: 7);

      final rows = await source.select(
        const RowQuery(
          'player_profile_view',
          'player_id, player_first_name, player_last_name, total_games, '
              'total_points, total_def_reb',
        ),
      );
      expect(rows, [
        {
          'player_id': 'p1',
          'player_first_name': 'Maya',
          'player_last_name': 'Lee',
          'total_games': 2,
          'total_points': 17,
          'total_def_reb': 4,
        },
      ]);
    });

    test('a player with no games shows zeros, not blanks', () async {
      await player('p1', 'Maya');
      final row = await source.selectOne(
        const RowQuery(
          'player_profile_view',
          'total_games, total_points, total_assist',
        ),
      );
      expect(row, {'total_games': 0, 'total_points': 0, 'total_assist': 0});
    });

    test('age band follows today\'s date at each boundary', () async {
      final today = DateTime.now().toUtc();
      DateTime yearsAgo(int n, {int dayOffset = 0}) =>
          DateTime.utc(today.year - n, today.month, today.day + dayOffset);

      // Birthday today: the new age counts. Birthday tomorrow: not yet.
      await player('a', 'TenToday', birth: ymd(yearsAgo(10)));
      await player(
        'b',
        'ElevenTomorrow',
        birth: ymd(yearsAgo(11, dayOffset: 1)),
      );
      await player('c', 'ElevenToday', birth: ymd(yearsAgo(11)));
      await player(
        'd',
        'ThirteenTomorrow',
        birth: ymd(yearsAgo(14, dayOffset: 1)),
      );
      await player('e', 'FourteenToday', birth: ymd(yearsAgo(14)));
      await player('f', 'NoBirthDate');

      final rows = await source.select(
        const RowQuery('player_profile_view', 'player_first_name, age_band'),
      );
      final bands = {
        for (final r in rows) r['player_first_name']: r['age_band'],
      };
      expect(bands, {
        'TenToday': '8U-10U',
        'ElevenTomorrow': '8U-10U',
        'ElevenToday': '11U-13U',
        'ThirteenTomorrow': '11U-13U',
        'FourteenToday': '14U-18U',
        // Unknown age has no band, as on Supabase since 2026-07-21.
        'NoBirthDate': null,
      });
    });

    test('ignores the user_id filter: the phone holds one family', () async {
      await player('p1', 'Maya');
      final rows = await source.select(
        const RowQuery(
          'player_profile_view',
          'player_id',
          eq: {'user_id': 'any-account-id'},
        ),
      );
      expect(rows.single['player_id'], 'p1');
    });
  });

  group('v_player_game_stats', () {
    test('decodes the stored insight into a map', () async {
      await player('p1', 'Maya');
      await game(
        'g1',
        'p1',
        '2026-01-01T10:00:00.000Z',
        insight: '{"text":"Great hustle","highlight_metric":"ppsa"}',
      );
      await game('g2', 'p1', '2026-01-02T10:00:00.000Z');

      final rows = await source.select(
        const RowQuery(
          'v_player_game_stats',
          'game_id, game_insights_json',
          orderBy: 'created_at',
        ),
      );
      expect(rows[0]['game_insights_json'], {
        'text': 'Great hustle',
        'highlight_metric': 'ppsa',
      });
      expect(rows[1]['game_insights_json'], isNull);
    });

    test(
      'game_insights is the insight text, as the Supabase view has it',
      () async {
        await player('p1', 'Maya');
        await game(
          'g1',
          'p1',
          '2026-01-01T10:00:00.000Z',
          insight: '{"text":"Great hustle"}',
        );
        final row = await source.selectOne(
          const RowQuery('v_player_game_stats', 'game_id, game_insights'),
        );
        expect(row, {'game_id': 'g1', 'game_insights': 'Great hustle'});
      },
    );

    test('unreadable stored JSON reads as no insight, not a crash', () async {
      await player('p1', 'Maya');
      await game('g1', 'p1', '2026-01-01T10:00:00.000Z', insight: '{broken');
      final row = await source.selectOne(
        const RowQuery('v_player_game_stats', 'game_insights_json'),
      );
      expect(row, {'game_insights_json': null});
    });
  });

  group('filters and sorting', () {
    test('equality on a boolean column, with game_live back as bool', () async {
      await player('p1', 'Maya');
      await game('g1', 'p1', '2026-01-01T10:00:00.000Z', live: true);
      await game('g2', 'p1', '2026-01-02T10:00:00.000Z');

      final live = await source.select(
        const RowQuery('games', 'id, game_live', eq: {'game_live': true}),
      );
      expect(live, [
        {'id': 'g1', 'game_live': true},
      ]);
      final notLive = await source.select(
        const RowQuery('games', 'game_live', eq: {'game_live': false}),
      );
      expect(notLive, [
        {'game_live': false},
      ]);
    });

    test('is-null filter', () async {
      await player('p1', 'Maya', birth: '2014-05-01');
      await player('p2', 'Theo');
      final rows = await source.select(
        const RowQuery('players', 'id', isNull: ['birth_date']),
      );
      expect(rows, [
        {'id': 'p2'},
      ]);
    });

    test('in-filter, and an empty list matches nothing', () async {
      await player('p1', 'Maya');
      await player('p2', 'Theo');
      await player('p3', 'Ava');
      final some = await source.select(
        const RowQuery(
          'players',
          'id',
          inColumn: 'id',
          inValues: ['p1', 'p3'],
          orderBy: 'id',
        ),
      );
      expect(some.map((r) => r['id']), ['p1', 'p3']);
      final none = await source.select(
        const RowQuery('players', 'id', inColumn: 'id', inValues: []),
      );
      expect(none, isEmpty);
    });

    test(
      'sorting ignores letter case and puts blanks last both ways',
      () async {
        await player('p1', 'Maya', last: 'brown');
        await player('p2', 'Theo', last: 'Adams');
        await player('p3', 'Ava');
        await player('p4', 'Zed', last: 'Clark');

        Future<List<Object?>> order({required bool ascending}) async =>
            (await source.select(
              RowQuery(
                'players',
                'last_name',
                orderBy: 'last_name',
                ascending: ascending,
              ),
            )).map((r) => r['last_name']).toList();

        expect(await order(ascending: true), ['Adams', 'brown', 'Clark', null]);
        expect(await order(ascending: false), [
          'Clark',
          'brown',
          'Adams',
          null,
        ]);
      },
    );

    test('limit and selectOne', () async {
      await player('p1', 'Maya');
      await player('p2', 'Theo');
      final one = await source.select(
        const RowQuery('players', 'id', orderBy: 'id', limit: 1),
      );
      expect(one, [
        {'id': 'p1'},
      ]);
      expect(
        await source.selectOne(
          const RowQuery('players', 'id', eq: {'id': 'nobody'}),
        ),
        isNull,
      );
    });

    test('stat_events attributes come back decoded', () async {
      await player('p1', 'Maya');
      await game('g1', 'p1', '2026-01-01T10:00:00.000Z');
      await db.insert('stat_events', {
        'id': 'e1',
        'game_id': 'g1',
        'player_id': 'p1',
        'event_type': 'two_made',
        'sequence_no': 1,
        'attributes': '{"zone":"paint"}',
      });
      final row = await source.selectOne(
        const RowQuery(
          'stat_events',
          'event_type, status, attributes',
          eq: {'game_id': 'g1'},
        ),
      );
      expect(row, {
        'event_type': 'two_made',
        'status': 'confirmed',
        'attributes': {'zone': 'paint'},
      });
    });
  });

  group('reference lists', () {
    test('positions come from the app, in id order', () async {
      final rows = await source.select(
        const RowQuery('player_positions_list', 'position_name', orderBy: 'id'),
      );
      expect(rows.map((r) => r['position_name']), kPlayerPositionNames);
    });

    test('tournament types come from the app', () async {
      final rows = await source.select(
        const RowQuery('event_types_list', 'id, name'),
      );
      expect(rows, [
        for (final t in kStoredEventTypes) {'id': t.id, 'name': t.name},
      ]);
    });
  });

  group('refusals', () {
    test('an unknown table is refused', () {
      expect(
        () => source.select(const RowQuery('subscriptions', 'id')),
        throwsArgumentError,
      );
    });

    test('a column that is not a plain name is refused', () {
      expect(
        () =>
            source.select(const RowQuery('players', 'id; DROP TABLE players')),
        throwsArgumentError,
      );
      expect(
        () =>
            source.select(const RowQuery('players', 'id', orderBy: 'id desc')),
        throwsArgumentError,
      );
    });
  });
}
