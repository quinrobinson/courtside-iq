// Backups on the phone - local-first LF17 (PR 3)
//
// The device side of lib/courtside_iq/local_store/backup.dart: reading and
// writing photo files, the share sheet (save), the file picker (open), and
// putting the app back into a known state after an open or a delete. Every
// rule about WHAT is in a backup lives in backup.dart and is tested there.

import 'dart:convert' show Utf8Decoder, utf8;
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '/courtside_iq/local_store/backup.dart';
import '/courtside_iq/local_store/local_photo_ref.dart';
import '/courtside_iq/local_store/photo_copy.dart';
import '/features/games/games_revision.dart';
import '/features/players/players_revision.dart';
import 'local_database.dart';
import 'phone_move.dart';

Future<Uint8List?> _readPhoto(String rel) async {
  final root = localPhotoRoot;
  if (root == null) return null;
  final f = File('$root/$rel');
  return await f.exists() ? f.readAsBytes() : null;
}

Future<void> _writePhoto(String rel, Uint8List bytes) async {
  final root = localPhotoRoot;
  if (root == null) throw StateError('local photo folder is not set up');
  final f = File('$root/$rel');
  await f.parent.create(recursive: true);
  await f.writeAsBytes(bytes, flush: true);
}

/// Removes photo files no player points at any more. Never throws.
Future<void> _removeUnusedPhotos(Set<String> keep) async {
  final root = localPhotoRoot;
  if (root == null) return;
  try {
    final dir = Directory('$root/players');
    if (!await dir.exists()) return;
    await for (final e in dir.list(recursive: true)) {
      if (e is! File) continue;
      final rel = e.path.substring(root.length + 1);
      if (!keep.contains(rel)) await e.delete();
    }
  } catch (_) {}
}

/// Bumped whenever a backup is saved or opened, or the phone is wiped, so
/// screens that show backup facts (the Menu's "last saved" date) reload. The
/// Menu is a tab kept alive by the shell, so it cannot rely on initState.
final ValueNotifier<int> backupRevision = ValueNotifier<int>(0);

/// "Save a backup file": builds the file and opens the phone's own "Save to…"
/// dialog. True only when the parent actually saved it.
///
/// NOT THE SHARE SHEET. That was the first version, and on iPhone "Save to
/// Files" closes the share sheet without reporting success, so a real save
/// read as a cancel (found on device 2026-12-18). The "Save to…" dialog says
/// plainly: a place, or cancelled. The cost is no direct email, and the
/// reminder's copy was changed in Figma to match.
Future<bool> saveBackupFile({DateTime? now}) async {
  final db = await LocalDatabase.instance;
  final photos = <String, Uint8List>{};
  for (final rel in await localPhotoPathsIn(db)) {
    final b = await _readPhoto(rel);
    if (b != null) photos[rel] = b;
  }
  final info = await PackageInfo.fromPlatform();
  final when = now ?? DateTime.now();
  final text = await buildBackupJson(
    db,
    photos: photos,
    appVersion: '${info.version} (${info.buildNumber})',
    now: when,
  );
  final day =
      '${when.year}-${when.month.toString().padLeft(2, '0')}-'
      '${when.day.toString().padLeft(2, '0')}';

  final path = await FilePicker.platform.saveFile(
    dialogTitle: 'Save a backup file',
    fileName: 'Courtside IQ backup $day.json',
    bytes: Uint8List.fromList(utf8.encode(text)),
  );
  if (path == null) return false;
  await recordBackupSaved(db, now: when);
  backupRevision.value++;
  return true;
}

/// "Open a backup file": lets the parent pick a file and checks it. Null when
/// they backed out of the picker; throws [BackupInvalid] for a bad file.
Future<ParsedBackup?> pickBackupFile() async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.any,
    withData: true,
  );
  final bytes = picked?.files.firstOrNull?.bytes;
  if (bytes == null) return null;
  // JSON is UTF-8; decode properly so names with accents survive.
  final text = _utf8(bytes);
  if (text == null) throw const BackupInvalid('unreadable');
  return parseBackup(text);
}

String? _utf8(Uint8List bytes) {
  try {
    return const Utf8Decoder().convert(bytes);
  } catch (_) {
    return null;
  }
}

/// Whether opening needs the "Replace what's on this phone?" confirm.
Future<bool> phoneNeedsReplaceConfirm() async =>
    phoneHasPlayers(await LocalDatabase.instance);

/// Opens a checked backup: photos first, then the data in one transaction.
/// If the data fails, the photos just written are removed again.
Future<void> openBackup(ParsedBackup backup) async {
  final db = await LocalDatabase.instance;
  final written = <String>[];
  try {
    for (final e in backup.photos.entries) {
      await _writePhoto(e.key, e.value);
      written.add(e.key);
    }
    await restoreBackup(db, backup);
  } catch (_) {
    final root = localPhotoRoot;
    for (final rel in written) {
      try {
        if (root != null) await File('$root/$rel').delete();
      } catch (_) {}
    }
    rethrow;
  }
  await _removeUnusedPhotos(await localPhotoPathsIn(db));
  await loadPhoneMoveState();
  backupRevision.value++;
  notifyPlayersChanged();
  notifyGamesChanged();
}

/// "Delete all data": every row, every install fact and every photo. The app
/// then starts again from onboarding with a new phone owner id.
Future<void> deleteAllPhoneData() async {
  final db = await LocalDatabase.instance;
  await eraseAllData(db);
  await _removeUnusedPhotos(const {});
  await loadPhoneMoveState();
  backupRevision.value++;
  notifyPlayersChanged();
  notifyGamesChanged();
}

/// After a move, and on later launches until it succeeds: downloads photos
/// that are still links to the server. Never throws.
Future<void> copyLinkedPhotosNow() async {
  if (localPhotoRoot == null) return;
  try {
    final moved = await copyLinkedPhotosToPhone(
      await LocalDatabase.instance,
      fetch: (url) async {
        final r = await http.get(url).timeout(const Duration(seconds: 20));
        return r.statusCode == 200 ? r.bodyBytes : null;
      },
      write: _writePhoto,
    );
    if (moved > 0) notifyPlayersChanged();
  } catch (_) {}
}

/// Whether to show "Keep a backup" now, with the game count for its line.
Future<({bool due, int games})> backupReminderState() async =>
    readBackupReminder(await LocalDatabase.instance);

/// "Not now" on the reminder.
Future<void> snoozeBackupReminderNow() async =>
    snoozeBackupReminder(await LocalDatabase.instance);

/// The date shown beside "Save a backup file", or null for never.
Future<DateTime?> lastBackupAt() async =>
    readLastBackupAt(await LocalDatabase.instance);
