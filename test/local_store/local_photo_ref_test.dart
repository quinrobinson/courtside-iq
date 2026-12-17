// Player photos on the phone - local-first LF9 (PR 4)
//
// A stored photo reference must resolve inside the photos folder, and never
// outside it, whatever the database holds.

import 'package:courtside_i_q/courtside_iq/local_store/local_photo_ref.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const root = '/data/app/docs';

  test('a reference round-trips to a file under the photos folder', () {
    final ref = localPhotoRef('players/p-1/abc-123.jpg');
    expect(ref, 'local-photo:players/p-1/abc-123.jpg');
    expect(isLocalPhotoRef(ref), isTrue);
    expect(
      localPhotoAbsolutePath(ref, root: root),
      '/data/app/docs/players/p-1/abc-123.jpg',
    );
  });

  test('web addresses and blanks are not local photos', () {
    for (final v in [
      null,
      '',
      'https://example.supabase.co/storage/v1/object/public/x.jpg',
    ]) {
      expect(isLocalPhotoRef(v), isFalse, reason: '$v');
      expect(localPhotoAbsolutePath(v, root: root), isNull, reason: '$v');
    }
  });

  test('a reference that tries to leave the photos folder is refused', () {
    for (final rel in [
      'players/../../etc/passwd',
      '../players/p1/a.jpg',
      'players/p1/../a.jpg',
      'other/p1/a.jpg',
      'players/p1/sub/a.jpg',
      'players/p1/',
      '/players/p1/a.jpg',
      r'players/p1/a\b.jpg',
    ]) {
      expect(
        localPhotoAbsolutePath('local-photo:$rel', root: root),
        isNull,
        reason: rel,
      );
    }
  });

  test('no root yet means no photo, not a crash', () {
    expect(localPhotoAbsolutePath('local-photo:players/p1/a.jpg'), isNull);
  });
}
