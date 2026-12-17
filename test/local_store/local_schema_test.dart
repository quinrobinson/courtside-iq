// Local database schema - local-first LF7
//
// Runs the real schema in a real SQLite (via sqflite_common_ffi) on the test
// machine. The point is to prove the rules parents' data depends on: deletes
// cascade the way prod's do, bad values are refused, and defaults match.

import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/reference_lists.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;

  Future<Database> openFresh() => databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: localOpenOptions(),
      );

  setUp(() async => db = await openFresh());
  tearDown(() => db.close());

  Future<int> count(String table) async =>
      firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table'))!;

  /// One player with one game holding a row in every child table.
  Future<void> seed() async {
    await db.insert('players', {
      'id': 'p1',
      'first_name': 'Maya',
      'player_position': 'Guard',
    });
    await db.insert('games', {'id': 'g1', 'player_id': 'p1'});
    await db.insert(
        'player_game_stats', {'id': 's1', 'game_id': 'g1', 'player_id': 'p1'});
    await db.insert('stat_events', {
      'id': 'e1',
      'game_id': 'g1',
      'player_id': 'p1',
      'event_type': 'two_made',
      'sequence_no': 1,
    });
    await db.insert('stat_events', {
      'id': 'e2',
      'game_id': 'g1',
      'player_id': 'p1',
      'event_type': 'assist',
      'sequence_no': 2,
      'merged_into': 'e1',
    });
    await db.insert('player_teams', {'team_name': 'Wolves', 'player_id': 'p1'});
    await db.insert('game_events', {
      'event_name': 'Spring Classic',
      'event_type': 'Short-Term',
      'player_id': 'p1',
    });
    await db.insert('player_development_insights', {
      'id': 'i1',
      'player_id': 'p1',
      'generated_at_game_id': 'g1',
      'games_included_count': 5,
      'model': 'm',
      'prompt_version': 'v3',
    });
    await db.insert('player_trend_snapshots',
        {'id': 't1', 'player_id': 'p1', 'as_of_game_id': 'g1'});
  }

  const childTables = [
    'games',
    'player_game_stats',
    'stat_events',
    'player_teams',
    'game_events',
    'player_development_insights',
    'player_trend_snapshots',
  ];

  test('creates every table and view at the current version', () async {
    final names = (await db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'"))
        .map((r) => r['name'])
        .toSet();
    expect(names, {'players', ...childTables, 'local_meta'});
    final views = (await db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'view'"))
        .map((r) => r['name'])
        .toSet();
    expect(views, {'player_profile_view', 'v_player_game_stats'});
    expect(await db.getVersion(), kLocalSchemaVersion);
  });

  test('foreign keys are enforced on the connection', () async {
    final fk = firstIntValue(await db.rawQuery('PRAGMA foreign_keys'));
    expect(fk, 1);
    await expectLater(
      db.insert('games', {'id': 'g9', 'player_id': 'nobody'}),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('deleting a player deletes everything of theirs', () async {
    await seed();
    await db.delete('players', where: 'id = ?', whereArgs: ['p1']);
    for (final t in childTables) {
      expect(await count(t), 0, reason: t);
    }
  });

  test('deleting a game deletes its stats, events, insight and snapshot, '
      'and keeps the player, teams and tournaments', () async {
    await seed();
    await db.delete('games', where: 'id = ?', whereArgs: ['g1']);
    for (final t in [
      'player_game_stats',
      'stat_events',
      'player_development_insights',
      'player_trend_snapshots',
    ]) {
      expect(await count(t), 0, reason: t);
    }
    expect(await count('players'), 1);
    expect(await count('player_teams'), 1);
    expect(await count('game_events'), 1);
  });

  test('a merged stat event loses its link, not its row, when the target goes',
      () async {
    await seed();
    await db.delete('stat_events', where: 'id = ?', whereArgs: ['e1']);
    final rows = await db.query('stat_events');
    expect(rows, hasLength(1));
    expect(rows.single['merged_into'], isNull);
  });

  group('refuses values prod refuses', () {
    setUp(seed);

    Future<void> refused(String table, Map<String, Object?> row) => expectLater(
          db.insert(table, row),
          throwsA(isA<DatabaseException>()),
        );

    Map<String, Object?> event(Map<String, Object?> overrides) => {
          'id': 'x',
          'game_id': 'g1',
          'player_id': 'p1',
          'event_type': 'steal',
          'sequence_no': 9,
          ...overrides,
        };

    test('unknown stat event type', () => refused('stat_events',
        event({'event_type': 'dunk'})));
    test('sequence number below 1',
        () => refused('stat_events', event({'sequence_no': 0})));
    test('duplicate sequence number in a game',
        () => refused('stat_events', event({'sequence_no': 1})));
    test('unknown source',
        () => refused('stat_events', event({'source': 'guess'})));
    test('unknown status',
        () => refused('stat_events', event({'status': 'maybe'})));
    test('confidence above 1',
        () => refused('stat_events', event({'confidence': 1.5})));
    test('unknown trend direction', () => refused('player_trend_snapshots', {
          'id': 't2',
          'player_id': 'p1',
          'as_of_game_id': 'g1',
          'trend_direction_ppsa': 'sideways',
        }));
    test('second snapshot for the same game', () => refused(
        'player_trend_snapshots',
        {'id': 't2', 'player_id': 'p1', 'as_of_game_id': 'g1'}));
    test('game_live other than 0 or 1',
        () => refused('games', {'id': 'g2', 'game_live': 2}));
    test('player without a first name', () => refused(
        'players', {'id': 'p2', 'player_position': 'Guard'}));
  });

  test('defaults match prod and timestamps use the stored format', () async {
    await seed();
    final event = (await db.query('stat_events', where: "id = 'e1'")).single;
    expect(event['source'], 'parent_tap');
    expect(event['status'], 'confirmed');
    expect(event['attributes'], '{}');
    final stats = (await db.query('player_game_stats')).single;
    expect(stats['points'], 0);
    expect((await db.query('games')).single['game_live'], 0);
    expect((await db.query('player_trend_snapshots')).single['games_in_window'],
        5);

    final stamp = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$');
    for (final t in ['players', 'games', 'stat_events', 'player_teams']) {
      final created = (await db.query(t)).first['created_at'] as String;
      expect(created, matches(stamp), reason: t);
    }
  });

  group('toStoredTimestamp', () {
    test('writes UTC with milliseconds and a Z', () {
      expect(
        toStoredTimestamp(DateTime.utc(2026, 3, 4, 5, 6, 7, 89)),
        '2026-03-04T05:06:07.089Z',
      );
    });

    test('converts local time to UTC', () {
      final t = DateTime.utc(2026, 12, 14, 16, 55, 42, 123);
      expect(toStoredTimestamp(t.toLocal()), toStoredTimestamp(t));
    });

    test('text order is time order', () {
      final a = toStoredTimestamp(DateTime.utc(2026, 1, 9, 23));
      final b = toStoredTimestamp(DateTime.utc(2026, 1, 10, 1));
      expect(a.compareTo(b), lessThan(0));
    });
  });

  test('data survives closing and reopening the file', () async {
    final path = '${(await databaseFactoryFfi.getDatabasesPath())}/'
        'lf7_reopen_${DateTime.now().microsecondsSinceEpoch}.db';
    var file = await databaseFactoryFfi.openDatabase(path,
        options: localOpenOptions());
    await file.insert('players',
        {'id': 'p1', 'first_name': 'Maya', 'player_position': 'Guard'});
    await file.close();
    file = await databaseFactoryFfi.openDatabase(path,
        options: localOpenOptions());
    expect(await file.query('players'), hasLength(1));
    await file.close();
    await databaseFactoryFfi.deleteDatabase(path);
  });

  test('refuses to open a database from a newer app version', () async {
    final path = '${(await databaseFactoryFfi.getDatabasesPath())}/'
        'lf7_newer_${DateTime.now().microsecondsSinceEpoch}.db';
    final newer = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: kLocalSchemaVersion + 1));
    await newer.close();
    await expectLater(
      databaseFactoryFfi.openDatabase(path, options: localOpenOptions()),
      throwsA(anything),
    );
    await databaseFactoryFfi.deleteDatabase(path);
  });

  test('every upgrade step up to the current version exists', () {
    for (var v = 2; v <= kLocalSchemaVersion; v++) {
      expect(kLocalMigrations[v], isNotNull, reason: 'version $v');
    }
  });

  group('reference lists match prod', () {
    test('positions, in picker order', () {
      expect(kPlayerPositionNames, [
        'Guard',
        'Forward',
        'Center',
        'Combo Guard',
        'Point Forward',
        'Stretch 4',
      ]);
    });

    test('stored event types', () {
      expect([for (final e in kStoredEventTypes) e.name],
          ['Short-Term', 'Long-Term']);
    });
  });
}
