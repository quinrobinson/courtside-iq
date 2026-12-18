// Move to phone - local-first LF17 (PR 1)
//
// The move's promises, each pinned: it copies the family and records it once,
// it never touches the server, a failure leaves the phone empty and unsettled
// so the next launch can try again, a count that does not match is a failure,
// and it refuses to run over a phone that already has its own players.

import 'dart:convert';

import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/local_store/move_to_phone.dart';
import 'package:courtside_i_q/courtside_iq/local_store/row_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'copy_down_fixture.dart';

/// Answers the first read from [first] and every later one from [later], to
/// stand in for a server that changed between the copy and the check.
class ChangingSupabase extends RowSource {
  ChangingSupabase(this.first, this.later);
  final FakeSupabase first;
  final FakeSupabase later;
  int _playersReads = 0;

  @override
  bool get isLocal => false;

  @override
  Future<List<Map<String, dynamic>>> select(RowQuery q) {
    if (q.table == 'players') _playersReads++;
    return (_playersReads > 1 ? later : first).select(q);
  }
}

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

  test('copies the family, checks it, and settles the phone once', () async {
    final progress = <double>[];
    int? shownPlayers, shownGames;
    final result = await moveAccountToPhone(
      remote: FakeSupabase(copyDownServer()),
      db: db,
      userId: 'me',
      onProgress: progress.add,
      onCounts: (p, g) {
        shownPlayers = p;
        shownGames = g;
      },
    );

    expect(result.players, 1);
    expect(result.games, 5);
    expect((shownPlayers, shownGames), (1, 5));
    expect(await count('players'), 1);
    expect(await count('games'), 5);
    expect(await count('player_game_stats'), 5);

    expect(await readMoveStatus(db), kMoveDone);
    expect(await readLocalMeta(db, kMoveOwnerKey), 'me');
    final counts = jsonDecode((await readLocalMeta(db, kMoveCountsKey))!);
    expect(counts['games'], 5);

    expect(progress, isNotEmpty);
    expect(progress.last, 1.0);
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
    }
  });

  test('only reads the server, never writes to it', () async {
    final remote = FakeSupabase(copyDownServer());
    final before = jsonEncode(remote.tables);
    await moveAccountToPhone(remote: remote, db: db, userId: 'me');
    // The fake has no write path at all; this pins that its rows are untouched
    // and every query was a read of this account's data.
    expect(jsonEncode(remote.tables), before);
    expect(remote.queries, isNotEmpty);
  });

  test('never runs twice: a settled phone is refused', () async {
    await moveAccountToPhone(
      remote: FakeSupabase(copyDownServer()),
      db: db,
      userId: 'me',
    );
    await expectLater(
      moveAccountToPhone(
        remote: FakeSupabase(copyDownServer()),
        db: db,
        userId: 'me',
      ),
      throwsStateError,
    );
    expect(await count('games'), 5);
  });

  test('a parent who started fresh is never moved', () async {
    await recordStartFresh(db);
    expect(await readMoveStatus(db), kMoveFresh);
    await expectLater(
      moveAccountToPhone(
        remote: FakeSupabase(copyDownServer()),
        db: db,
        userId: 'me',
      ),
      throwsStateError,
    );
  });

  test('refuses a phone that already has its own players', () async {
    await db.insert('players', {
      'id': 'local',
      'first_name': 'Local',
      'player_position': 'Guard',
    });
    await expectLater(
      moveAccountToPhone(
        remote: FakeSupabase(copyDownServer()),
        db: db,
        userId: 'me',
      ),
      throwsStateError,
    );
    expect(await count('players'), 1);
    expect(await readMoveStatus(db), isNull);
  });

  test(
    'a failed read leaves the phone empty and the move still owed',
    () async {
      await expectLater(
        moveAccountToPhone(
          remote: FakeSupabase(copyDownServer(), failOn: 'stat_events'),
          db: db,
          userId: 'me',
        ),
        throwsA(isA<MoveFailed>()),
      );
      expect(await count('players'), 0);
      expect(await count('games'), 0);
      expect(await readMoveStatus(db), isNull);
    },
  );

  test(
    'a server that changed mid-move is a failure, and the phone is emptied',
    () async {
      final later = copyDownServer();
      later['games']!.add({
        'id': 'g6',
        'user_id': 'me',
        'player_id': 'maya',
        'created_at': ts(6),
        'game_live': false,
      });
      await expectLater(
        moveAccountToPhone(
          remote: ChangingSupabase(
            FakeSupabase(copyDownServer()),
            FakeSupabase(later),
          ),
          db: db,
          userId: 'me',
        ),
        throwsA(
          isA<MoveFailed>().having(
            (e) => e.reason,
            'reason',
            contains('games'),
          ),
        ),
      );
      expect(await count('players'), 0);
      expect(await count('games'), 0);
      expect(await count('player_game_stats'), 0);
      expect(await readMoveStatus(db), isNull);
    },
  );

  test(
    'an account with nothing on the server still settles the phone',
    () async {
      final result = await moveAccountToPhone(
        remote: FakeSupabase(copyDownServer()),
        db: db,
        userId: 'nobody',
      );
      expect(result.players, 0);
      expect(result.games, 0);
      expect(await readMoveStatus(db), kMoveDone);
    },
  );

  // LF17 PR 2: who owns the phone once nobody signs in.
  test('a phone with no move gets one owner id, made once and kept', () async {
    final a = await readOrMakePhoneOwner(db);
    final b = await readOrMakePhoneOwner(db);
    expect(a, isNotEmpty);
    expect(b, a);
    expect(await readMovedOwner(db), isNull);
  });

  test('after a move the owner is the account the games came from', () async {
    await readOrMakePhoneOwner(db); // a made-up id from before the move
    await moveAccountToPhone(
      remote: FakeSupabase(copyDownServer()),
      db: db,
      userId: 'u1',
    );
    expect(await readMovedOwner(db), 'u1');
    expect(await readOrMakePhoneOwner(db), 'u1');
  });

  test('starting fresh records no account to purchase under', () async {
    await recordStartFresh(db);
    expect(await readMovedOwner(db), isNull);
    expect(await readOrMakePhoneOwner(db), isNotEmpty);
  });
}
