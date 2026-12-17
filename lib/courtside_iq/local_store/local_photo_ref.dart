// Player photos on the phone - local-first LF9 (PR 4)
//
// With the local-first switch on, a player's photo is a file in the app's own
// documents folder, never uploaded. `players.player_profile_pic` then holds a
// REFERENCE, not a URL:
//
//   local-photo:players/<playerId>/<uuid>.<ext>
//
// RELATIVE ON PURPOSE. iOS moves an app's container to a new absolute path on
// updates and restores, so a stored absolute path would break every photo
// after the next update. The reference is joined to [localPhotoRoot], which
// is read fresh at every launch.
//
// Pure Dart: no Flutter, no dart:io, so it is testable anywhere.

const String kLocalPhotoScheme = 'local-photo:';

/// The app's documents folder, set once at startup (main.dart) when the
/// local-first switch is on. Null until then, and in every build with the
/// switch off.
String? localPhotoRoot;

bool isLocalPhotoRef(String? value) =>
    value != null && value.startsWith(kLocalPhotoScheme);

/// The reference stored for a photo at [relativePath].
String localPhotoRef(String relativePath) => '$kLocalPhotoScheme$relativePath';

/// The relative path inside a reference, or null when [value] is not a local
/// reference or tries to leave the photos folder.
///
/// The guard matters even though the app writes these itself: the value is
/// read from the database, and the database is restored from backups and,
/// later, migrated from Supabase. Nothing read from it is trusted to name a
/// file outside `players/`.
String? localPhotoRelativePath(String? value) {
  if (!isLocalPhotoRef(value)) return null;
  final rel = value!.substring(kLocalPhotoScheme.length);
  final parts = rel.split('/');
  final safe =
      parts.length == 3 &&
      parts.first == 'players' &&
      parts.every((p) => RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(p)) &&
      !parts.any((p) => p == '.' || p == '..');
  return safe ? rel : null;
}

/// The absolute path of a local photo, or null when it cannot be resolved.
String? localPhotoAbsolutePath(String? value, {String? root}) {
  final rel = localPhotoRelativePath(value);
  final base = root ?? localPhotoRoot;
  if (rel == null || base == null) return null;
  return '$base/$rel';
}
