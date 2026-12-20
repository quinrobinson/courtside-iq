// Backup files - local-first LF17 (PR 3)
//
// With no server, a backup file is a parent's safety net for a lost or
// replaced phone. One file holds everything: every table on the phone, the
// few install facts that must travel with the data (who the games came from,
// so a past subscriber stays Premium), and player photos as base64.
//
// THE FILE IS PLAIN JSON on purpose. No new package, readable in a pinch, and
// small: a family's whole history is a few hundred rows plus a handful of
// photos already resized to 1024px.
//
// OPENING A BACKUP REPLACES EVERYTHING, in one transaction: either the whole
// backup lands or the phone is left exactly as it was. Nothing read from the
// file is trusted: the format and versions are checked, only known tables are
// written, unknown columns are dropped, and photo paths must stay inside the
// photos folder (the same guard as local_photo_ref.dart).
//
// Pure Dart (sqflite_common only), so every rule here is tested on a computer.
// Reading and writing photo FILES, the share sheet and the file picker live in
// lib/backend/local/backup_service.dart.

import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;

import 'copy_down.dart' show kCopyDownTables;
import 'local_photo_ref.dart';
import 'local_schema.dart';
import 'move_to_phone.dart';

/// What every backup file says it is.
const String kBackupFormat = 'courtside-iq-backup';

/// The file layout version. A file from a NEWER app is refused rather than
/// half-read.
const int kBackupVersion = 1;

/// local_meta keys kept by this feature.
const String kLastBackupAtKey = 'last_backup_at';
const String kGamesAtLastBackupKey = 'backup_games_at';
const String kBackupSnoozeKey = 'backup_snooze_until_games';

/// The install facts that travel inside a backup. Everything else in
/// local_meta (schema bookkeeping, backup timing) belongs to this phone.
const Set<String> _kTravellingMeta = {
  kMoveStatusKey,
  kMoveOwnerKey,
  kPhoneOwnerKey,
  kMoveAtKey,
  kMoveCountsKey,
};

/// A file that is not a usable backup. Nothing on the phone was touched.
class BackupInvalid implements Exception {
  const BackupInvalid(this.reason);
  final String reason;
  @override
  String toString() => 'BackupInvalid: $reason';
}

/// A backup that passed every check and is ready to open.
class ParsedBackup {
  const ParsedBackup({
    required this.tables,
    required this.meta,
    required this.photos,
    required this.createdAt,
  });

  final Map<String, List<Map<String, Object?>>> tables;
  final Map<String, String> meta;

  /// Relative photo path (players/<id>/<file>) to bytes.
  final Map<String, Uint8List> photos;
  final DateTime? createdAt;

  int get players => tables['players']?.length ?? 0;
  int get games => tables['games']?.length ?? 0;
}

/// The relative paths of every local photo the phone's players point at.
Future<Set<String>> localPhotoPathsIn(DatabaseExecutor db) async {
  final rows = await db.query('players', columns: ['player_profile_pic']);
  final out = <String>{};
  for (final r in rows) {
    final rel = localPhotoRelativePath(r['player_profile_pic'] as String?);
    if (rel != null) out.add(rel);
  }
  return out;
}

/// Builds the backup file's text from the phone's database and the photo
/// bytes the caller read (keyed by relative path; missing files are skipped).
Future<String> buildBackupJson(
  DatabaseExecutor db, {
  required Map<String, Uint8List> photos,
  required String appVersion,
  DateTime? now,
}) async {
  final tables = <String, Object?>{};
  for (final t in kCopyDownTables) {
    tables[t] = await db.query(t);
  }
  final metaRows = await db.query('local_meta');
  final meta = <String, String>{
    for (final r in metaRows)
      if (_kTravellingMeta.contains(r['key']) && r['value'] != null)
        r['key'] as String: r['value'] as String,
  };
  return jsonEncode({
    'format': kBackupFormat,
    'version': kBackupVersion,
    'schema': kLocalSchemaVersion,
    'createdAt': toStoredTimestamp(now ?? DateTime.now()),
    'app': appVersion,
    'tables': tables,
    'meta': meta,
    'photos': {
      for (final e in photos.entries) e.key: base64Encode(e.value),
    },
  });
}

/// Reads and checks a backup file. Throws [BackupInvalid] for anything that
/// is not a backup this app can open.
ParsedBackup parseBackup(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    throw const BackupInvalid('not JSON');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const BackupInvalid('not an object');
  }
  if (decoded['format'] != kBackupFormat) {
    throw const BackupInvalid('not a Courtside IQ backup');
  }
  final version = decoded['version'];
  final schema = decoded['schema'];
  if (version is! int || version < 1 || version > kBackupVersion) {
    throw const BackupInvalid('unsupported file version');
  }
  if (schema is! int || schema < 1 || schema > kLocalSchemaVersion) {
    throw const BackupInvalid('made by a newer app');
  }

  final rawTables = decoded['tables'];
  if (rawTables is! Map<String, dynamic>) {
    throw const BackupInvalid('no tables');
  }
  final tables = <String, List<Map<String, Object?>>>{};
  for (final t in kCopyDownTables) {
    final rows = rawTables[t];
    if (rows == null) {
      tables[t] = const [];
      continue;
    }
    if (rows is! List) throw BackupInvalid('$t is not a list');
    tables[t] = [
      for (final r in rows)
        if (r is Map<String, dynamic>)
          Map<String, Object?>.from(r)
        else
          throw BackupInvalid('$t has a bad row'),
    ];
  }

  final meta = <String, String>{};
  final rawMeta = decoded['meta'];
  if (rawMeta is Map<String, dynamic>) {
    for (final e in rawMeta.entries) {
      if (_kTravellingMeta.contains(e.key) && e.value is String) {
        meta[e.key] = e.value as String;
      }
    }
  }

  final photos = <String, Uint8List>{};
  final rawPhotos = decoded['photos'];
  if (rawPhotos is Map<String, dynamic>) {
    for (final e in rawPhotos.entries) {
      // The same guard the app uses when reading a photo: nothing in a file
      // may name a path outside players/<id>/<file>.
      final rel = localPhotoRelativePath(localPhotoRef(e.key));
      if (rel == null || e.value is! String) {
        throw const BackupInvalid('bad photo path');
      }
      try {
        photos[rel] = base64Decode(e.value as String);
      } catch (_) {
        throw const BackupInvalid('bad photo data');
      }
    }
  }

  final created = decoded['createdAt'];
  return ParsedBackup(
    tables: tables,
    meta: meta,
    photos: photos,
    createdAt: created is String ? DateTime.tryParse(created) : null,
  );
}

Future<Set<String>> _columns(DatabaseExecutor db, String table) async {
  final rows = await db.rawQuery('PRAGMA table_info($table)');
  return {for (final r in rows) r['name'] as String};
}

Future<int> _count(DatabaseExecutor db, String table) async =>
    firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')) ?? 0;

/// Whether the phone holds any players (so opening a backup must ask first).
Future<bool> phoneHasPlayers(DatabaseExecutor db) async =>
    await _count(db, 'players') > 0;

Future<void> _clearData(DatabaseExecutor txn) async {
  for (final t in kCopyDownTables.reversed) {
    await txn.delete(t);
  }
}

/// Replaces everything on the phone with [backup], all or nothing. The phone
/// is settled afterwards (it holds the parent's data), and counts as backed
/// up as of the file's date.
Future<void> restoreBackup(Database db, ParsedBackup backup,
    {DateTime? now}) async {
  await db.transaction((txn) async {
    // Rows reference each other (stat_events even references itself), so the
    // foreign keys are checked once at commit, not row by row. A backup whose
    // rows do not line up fails the commit and nothing changes.
    await txn.execute('PRAGMA defer_foreign_keys = ON');
    await _clearData(txn);
    for (final t in kCopyDownTables) {
      final cols = await _columns(txn, t);
      for (final row in backup.tables[t]!) {
        final kept = {
          for (final e in row.entries)
            if (cols.contains(e.key)) e.key: _toSqlValue(e.value),
        };
        if (kept.isEmpty) continue;
        await txn.insert(t, kept);
      }
    }
    // Check the links BEFORE commit and throw inside the transaction, so it
    // rolls back cleanly. Leaving it to the commit itself is not safe: a
    // commit that fails on a deferred foreign key leaves the transaction open
    // and the database stuck.
    final broken = await txn.rawQuery('PRAGMA foreign_key_check');
    if (broken.isNotEmpty) {
      throw const BackupInvalid('rows do not line up');
    }
    for (final k in _kTravellingMeta) {
      await txn.delete('local_meta', where: 'key = ?', whereArgs: [k]);
    }
    final meta = {...backup.meta};
    meta.putIfAbsent(kMoveStatusKey, () => kMoveFresh);
    meta[kLastBackupAtKey] =
        toStoredTimestamp(backup.createdAt ?? now ?? DateTime.now());
    meta[kGamesAtLastBackupKey] = '${backup.games}';
    await txn.delete('local_meta', where: 'key = ?', whereArgs: [kBackupSnoozeKey]);
    for (final e in meta.entries) {
      await txn.insert('local_meta', {'key': e.key, 'value': e.value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  });
}

/// JSON gives back what SQLite can store; nested values (jsonb columns that
/// came through as objects) are stored as JSON text, the local convention.
Object? _toSqlValue(Object? v) {
  if (v is Map || v is List) return jsonEncode(v);
  if (v is bool) return v ? 1 : 0;
  return v;
}

/// "Delete all data": every row and every install fact. The next launch makes
/// a fresh phone owner id and the parent starts from onboarding.
Future<void> eraseAllData(Database db) async {
  await db.transaction((txn) async {
    await _clearData(txn);
    await txn.delete('local_meta');
  });
}

/// Records a saved backup: when, and how many games it held.
Future<void> recordBackupSaved(DatabaseExecutor db, {DateTime? now}) async {
  final games = await _count(db, 'games');
  for (final e in {
    kLastBackupAtKey: toStoredTimestamp(now ?? DateTime.now()),
    kGamesAtLastBackupKey: '$games',
  }.entries) {
    await db.insert('local_meta', {'key': e.key, 'value': e.value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
  await db.delete('local_meta', where: 'key = ?', whereArgs: [kBackupSnoozeKey]);
}

/// When the last backup was saved or opened, or null for never.
Future<DateTime?> readLastBackupAt(DatabaseExecutor db) async {
  final v = await readLocalMeta(db, kLastBackupAtKey);
  return v == null ? null : DateTime.tryParse(v);
}

// --- The reminder (1390:6622) ----------------------------------------------

/// First reminder once this many games are logged with no backup.
const int kBackupFirstReminderGames = 10;

/// After a backup, the next reminder once this many more games are logged.
const int kBackupRepeatGames = 20;

/// "Not now" waits this many more games.
const int kBackupSnoozeGames = 10;

/// Whether to show "Keep a backup" now. Pure, so the rule is tested exactly.
bool backupReminderDue({
  required int games,
  int? gamesAtLastBackup,
  int? snoozeUntilGames,
}) {
  final threshold = gamesAtLastBackup == null
      ? kBackupFirstReminderGames
      : gamesAtLastBackup + kBackupRepeatGames;
  if (games < threshold) return false;
  if (snoozeUntilGames != null && games < snoozeUntilGames) return false;
  return true;
}

/// Reads the facts and answers [backupReminderDue] for this phone. Returns the
/// game count too, for the sheet's "You've logged N games".
Future<({bool due, int games})> readBackupReminder(DatabaseExecutor db) async {
  final games = await _count(db, 'games');
  int? asInt(String? v) => v == null ? null : int.tryParse(v);
  final due = backupReminderDue(
    games: games,
    gamesAtLastBackup: asInt(await readLocalMeta(db, kGamesAtLastBackupKey)),
    snoozeUntilGames: asInt(await readLocalMeta(db, kBackupSnoozeKey)),
  );
  return (due: due, games: games);
}

/// "Not now" on the reminder.
Future<void> snoozeBackupReminder(DatabaseExecutor db) async {
  final games = await _count(db, 'games');
  await db.insert(
      'local_meta',
      {'key': kBackupSnoozeKey, 'value': '${games + kBackupSnoozeGames}'},
      conflictAlgorithm: ConflictAlgorithm.replace);
}
