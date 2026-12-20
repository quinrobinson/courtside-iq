// Backup files - local-first LF17 (PR 3)
//
// The promises: a backup opens back into exactly what was saved, a bad file
// changes nothing, opening replaces rather than merges, "Delete all data"
// leaves nothing behind, and the reminder follows its rule to the game.

import 'dart:convert';
import 'dart:typed_data';

import 'package:courtside_i_q/courtside_iq/local_store/backup.dart';
import 'package:courtside_i_q/courtside_iq/local_store/copy_down.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/local_store/move_to_phone.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'copy_down_fixture.dart';

// Each call is its own phone: in-memory databases are shared by default.
Future<Database> _open() {
  final o = localOpenOptions();
  o.singleInstance = false;
  return databaseFactoryFfi.openDatabase(inMemoryDatabasePath, options: o);
}

Future<int> _n(Database db, String t) async =>
    firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $t')) ?? 0;

Future<Map<String, int>> _counts(Database db) async =>
    {for (final t in kCopyDownTables) t: await _n(db, t)};

void main() {
  sqfliteFfiInit();
  late Database a;
  late Database b;

  setUp(() async {
    a = await _open();
    b = await _open();
    await moveAccountToPhone(
        remote: FakeSupabase(copyDownServer()), db: a, userId: 'me');
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  test('a backup opens into exactly what was saved', () async {
    final photo = Uint8List.fromList([1, 2, 3, 4]);
    final text = await buildBackupJson(a,
        photos: {'players/maya/p1.jpg': photo}, appVersion: '2.2.0 (400)');
    final parsed = parseBackup(text);
    await restoreBackup(b, parsed);

    expect(await _counts(b), await _counts(a));
    expect(await _n(b, 'players'), greaterThan(0));
    for (final t in kCopyDownTables) {
      expect(await b.query(t, orderBy: 'id'), await a.query(t, orderBy: 'id'),
          reason: t);
    }
    expect(parsed.photos['players/maya/p1.jpg'], photo);
    // The account the games came from travels, so a past subscriber stays
    // Premium on the new phone.
    expect(await readMovedOwner(b), 'me');
    expect(await readMoveStatus(b), kMoveDone);
    expect(await readLastBackupAt(b), isNotNull);
  });

  test('opening replaces what was on the phone, it does not merge', () async {
    await moveAccountToPhone(
        remote: FakeSupabase(copyDownServer()), db: b, userId: 'me');
    await b.insert('players', {'id': 'extra', 'first_name': 'Extra', 'player_position': 'Guard'});
    final parsed = parseBackup(
        await buildBackupJson(a, photos: const {}, appVersion: 'x'));
    expect(await phoneHasPlayers(b), isTrue);
    await restoreBackup(b, parsed);
    expect(await b.query('players', where: 'id = ?', whereArgs: ['extra']),
        isEmpty);
    expect(await _counts(b), await _counts(a));
  });

  test('a fresh phone that opens a backup is settled', () async {
    final fresh = await _open();
    await fresh.insert('players', {'id': 'p', 'first_name': 'P', 'player_position': 'Guard'});
    await recordStartFresh(fresh);
    final parsed = parseBackup(
        await buildBackupJson(fresh, photos: const {}, appVersion: 'x'));
    await restoreBackup(b, parsed);
    expect(await readMoveStatus(b), kMoveFresh);
    expect(await readMovedOwner(b), isNull);
    await fresh.close();
  });

  group('a bad file changes nothing', () {
    Future<void> refuses(String text) async {
      final before = await _counts(a);
      expect(() => parseBackup(text), throwsA(isA<BackupInvalid>()));
      expect(await _counts(a), before);
    }

    test('not JSON', () => refuses('hello'));
    test('JSON but not a backup', () => refuses('{"a":1}'));
    test('from a newer app', () async {
      final m = jsonDecode(
              await buildBackupJson(a, photos: const {}, appVersion: 'x'))
          as Map<String, dynamic>;
      m['schema'] = kLocalSchemaVersion + 1;
      await refuses(jsonEncode(m));
      m['schema'] = kLocalSchemaVersion;
      m['version'] = kBackupVersion + 1;
      await refuses(jsonEncode(m));
    });
    test('a photo path that leaves the photos folder', () async {
      final m = jsonDecode(
              await buildBackupJson(a, photos: const {}, appVersion: 'x'))
          as Map<String, dynamic>;
      m['photos'] = {'../../secret': base64Encode([1])};
      await refuses(jsonEncode(m));
    });

    test('rows that do not line up roll back the whole open', () async {
      final m = jsonDecode(
              await buildBackupJson(a, photos: const {}, appVersion: 'x'))
          as Map<String, dynamic>;
      // A stat row for a game that is not in the file.
      (m['tables']['player_game_stats'] as List).add({
        'id': 'orphan',
        'game_id': 'no-such-game',
        'player_id': 'maya',
      });
      final before = await _counts(a);
      await expectLater(restoreBackup(a, parseBackup(jsonEncode(m))),
          throwsA(isA<BackupInvalid>()));
      expect(await _counts(a), before);
    });
  });

  test('unknown columns in a file are dropped, not fatal', () async {
    final m = jsonDecode(
            await buildBackupJson(a, photos: const {}, appVersion: 'x'))
        as Map<String, dynamic>;
    (m['tables']['players'] as List).first['from_the_future'] = 'x';
    await restoreBackup(b, parseBackup(jsonEncode(m)));
    expect(await _n(b, 'players'), await _n(a, 'players'));
  });

  test('Delete all data leaves nothing behind', () async {
    await recordBackupSaved(a);
    await eraseAllData(a);
    for (final t in kCopyDownTables) {
      expect(await _n(a, t), 0, reason: t);
    }
    expect(await _n(a, 'local_meta'), 0);
    expect(await readMoveStatus(a), isNull);
  });

  group('the reminder rule', () {
    test('first at 10 games with no backup', () {
      expect(backupReminderDue(games: 9), isFalse);
      expect(backupReminderDue(games: 10), isTrue);
    });
    test('Not now waits 10 more games', () {
      expect(backupReminderDue(games: 12, snoozeUntilGames: 20), isFalse);
      expect(backupReminderDue(games: 20, snoozeUntilGames: 20), isTrue);
    });
    test('after a backup, again every 20 games', () {
      expect(backupReminderDue(games: 29, gamesAtLastBackup: 10), isFalse);
      expect(backupReminderDue(games: 30, gamesAtLastBackup: 10), isTrue);
    });
    test('saving clears a snooze and resets the count', () async {
      await snoozeBackupReminder(a);
      await recordBackupSaved(a);
      final r = await readBackupReminder(a);
      expect(r.due, isFalse);
    });
  });
}
