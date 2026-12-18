// Copy moved parents' photos onto the phone - local-first LF17 (PR 3)
//
// The move (PR 1) copies rows, and a player's photo row holds a LINK to the
// server's storage. That link stops working when Supabase shuts down, and a
// backup file cannot carry a link's picture. So after a move, every photo that
// is still a link is downloaded once, saved in the app's documents folder, and
// the player is pointed at the saved copy (see local_photo_ref.dart).
//
// BEST EFFORT, ONE PLAYER AT A TIME. A failed download leaves that player's
// link as it was, to be tried on a later launch; nothing is ever lost here.
//
// Pure Dart: the download and the file write are passed in, so this is tested
// on a computer.

import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';

import 'local_photo_ref.dart';

/// Downloads a photo, or null when it could not be fetched.
typedef PhotoFetch = Future<Uint8List?> Function(Uri url);

/// Saves bytes at a path relative to the photos root.
typedef PhotoWrite = Future<void> Function(String relativePath, Uint8List bytes);

/// Downloads every linked photo onto the phone. Returns how many moved.
Future<int> copyLinkedPhotosToPhone(
  Database db, {
  required PhotoFetch fetch,
  required PhotoWrite write,
}) async {
  final rows = await db.query('players', columns: ['id', 'player_profile_pic']);
  var moved = 0;
  for (final r in rows) {
    final id = r['id'] as String?;
    final pic = r['player_profile_pic'] as String?;
    if (id == null || pic == null || isLocalPhotoRef(pic)) continue;
    final url = Uri.tryParse(pic);
    if (url == null || !(url.scheme == 'https' || url.scheme == 'http')) {
      continue;
    }
    // The player id becomes a folder name: only ids that pass the same guard
    // the app reads photos through.
    final ext = _extensionOf(url);
    final rel = 'players/$id/${const Uuid().v4()}.$ext';
    if (localPhotoRelativePath(localPhotoRef(rel)) == null) continue;
    try {
      final bytes = await fetch(url);
      if (bytes == null || bytes.isEmpty) continue;
      await write(rel, bytes);
      await db.update('players', {'player_profile_pic': localPhotoRef(rel)},
          where: 'id = ?', whereArgs: [id]);
      moved++;
    } catch (_) {
      // Keep the link; a later launch tries again.
    }
  }
  return moved;
}

String _extensionOf(Uri url) {
  final last = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
  final dot = last.lastIndexOf('.');
  final ext = dot < 0 ? '' : last.substring(dot + 1).toLowerCase();
  return const {'jpg', 'jpeg', 'png', 'webp', 'heic'}.contains(ext)
      ? ext
      : 'jpg';
}
