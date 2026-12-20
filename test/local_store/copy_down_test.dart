// Copy-down - local-first LF9 (PR 5)
//
// A fake Supabase answers with rows shaped the way Supabase returns them
// (user_id on owner tables, jsonb as maps, booleans, timestamptz with
// microseconds and +00:00). The copy must land them on the phone so the
// screens read the same family, and touch nothing else.

import 'package:courtside_i_q/courtside_iq/local_store/copy_down.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_row_source.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/features/games/game_detail_repository.dart';
import 'package:courtside_i_q/features/home/today_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'copy_down_fixture.dart';


void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: localOpenOptions(),
    );
  });
  tearDown(() => db.close());

  Future<int> count(String table) async =>
      firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table'))!;


  test('copies one family, every table, shaped for the phone', () async {
    final counts = await copyDown(
      remote: FakeSupabase(copyDownServer()),
      db: db,
      userId: 'me',
    );
    expect(counts, {
      'players': 1,
      'games': 5,
      'player_game_stats': 5,
      'stat_events': 1,
      'player_teams': 1,
      'game_events': 1,
      'player_development_insights': 1,
      'player_trend_snapshots': 1,
    });

    final game = (await db.query('games', where: "id = 'g1'")).single;
    expect(game['created_at'], '2026-03-01T18:00:00.123Z');
    expect(game['game_live'], 0);
    expect(
      (await db.query('games', where: "id = 'g5'")).single['game_live'],
      1,
    );
    expect(
      (await db.query('stat_events')).single['attributes'],
      '{"zone":"paint"}',
    );
    // Copied as it was, not recomputed.
    expect(
      (await db.query('player_trend_snapshots')).single['rolling_ppsa'],
      1.1,
    );
  });

  test('the screens read the copied family as Supabase showed it', () async {
    await copyDown(remote: FakeSupabase(copyDownServer()), db: db, userId: 'me');
    final source = LocalRowSource(() async => db);

    final today = await TodayRepository(source: source).load();
    expect(today.playerCount, 1);
    expect(today.recentGames.map((g) => g.gameId), [
      'g5',
      'g4',
      'g3',
      'g2',
      'g1',
    ]);
    expect(
      today.headerPlayers.single.headline,
      'Maya is sharing the ball more',
    );

    final detail = await GameDetailRepository(source: source).load('g1');
    expect(detail!.insight?.text, 'Strong finish');
    expect(detail.events, hasLength(1));
    expect(detail.points, 11);
  });

  test(
    'replaces what was on the phone, and twice is the same as once',
    () async {
      await db.insert('players', {
        'id': 'old',
        'first_name': 'Old',
        'player_position': 'Guard',
      });
      await copyDown(remote: FakeSupabase(copyDownServer()), db: db, userId: 'me');
      final first = await db.query('player_game_stats', orderBy: 'id');
      await copyDown(remote: FakeSupabase(copyDownServer()), db: db, userId: 'me');

      expect((await db.query('players')).map((r) => r['id']), ['maya']);
      expect(await db.query('player_game_stats', orderBy: 'id'), first);
    },
  );

  test('a failed read leaves the phone exactly as it was', () async {
    await db.insert('players', {
      'id': 'old',
      'first_name': 'Old',
      'player_position': 'Guard',
    });
    await expectLater(
      copyDown(
        remote: FakeSupabase(copyDownServer(), failOn: 'stat_events'),
        db: db,
        userId: 'me',
      ),
      throwsException,
    );
    expect((await db.query('players')).map((r) => r['id']), ['old']);
    expect(await count('games'), 0);
  });

  test('a row whose parent is not this family\'s is skipped', () async {
    final s = copyDownServer();
    s['player_game_stats']!.add({
      'id': 'orphan',
      'game_id': 'deleted-game',
      'player_id': 'maya',
    });
    final counts = await copyDown(
      remote: FakeSupabase(s),
      db: db,
      userId: 'me',
    );
    expect(counts['player_game_stats'], 5);
  });

  test('refuses the phone as a source and a missing account', () {
    expect(
      () => copyDown(
        remote: LocalRowSource(() async => db),
        db: db,
        userId: 'me',
      ),
      throwsArgumentError,
    );
    expect(
      () => copyDown(remote: FakeSupabase(copyDownServer()), db: db, userId: ''),
      throwsArgumentError,
    );
  });

  test('asks for ids in batches small enough for a request URL', () async {
    final s = copyDownServer();
    for (var i = 0; i < 250; i++) {
      s['games']!.add({
        'id': 'x$i',
        'user_id': 'me',
        'player_id': 'maya',
        'created_at': ts(20),
        'game_live': false,
      });
    }
    final fake = FakeSupabase(s);
    await copyDown(remote: fake, db: db, userId: 'me');
    final statsQueries = fake.queries
        .where((q) => q.table == 'player_game_stats')
        .toList();
    expect(statsQueries, hasLength(3));
    expect(statsQueries.every((q) => q.inValues.length <= 100), isTrue);
    expect(await count('games'), 255);
  });
}
