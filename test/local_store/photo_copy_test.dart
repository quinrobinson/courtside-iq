// Copying moved parents' photos onto the phone (LF17 PR 3).

import 'dart:typed_data';

import 'package:courtside_i_q/courtside_iq/local_store/local_photo_ref.dart';
import 'package:courtside_i_q/courtside_iq/local_store/local_schema.dart';
import 'package:courtside_i_q/courtside_iq/local_store/photo_copy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    final o = localOpenOptions();
    o.singleInstance = false;
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath, options: o);
    await db.insert('players', {
      'id': 'maya', 'first_name': 'Maya', 'player_position': 'Guard',
      'player_profile_pic': 'https://x/storage/v1/object/public/p/a.png',
    });
    await db.insert('players', {
      'id': 'jo', 'first_name': 'Jo', 'player_position': 'Guard',
      'player_profile_pic': 'https://x/storage/v1/object/public/p/broken.jpg',
    });
    await db.insert('players', {
      'id': 'sam', 'first_name': 'Sam', 'player_position': 'Guard',
      'player_profile_pic': 'local-photo:players/sam/already.jpg',
    });
    await db.insert('players', {
      'id': 'nopic', 'first_name': 'No', 'player_position': 'Guard',
    });
  });
  tearDown(() => db.close());

  Future<String?> pic(String id) async => (await db.query('players',
          where: 'id = ?', whereArgs: [id]))
      .first['player_profile_pic'] as String?;

  test('a linked photo is saved on the phone and the player points at it',
      () async {
    final written = <String, Uint8List>{};
    final fetched = <String>[];
    final moved = await copyLinkedPhotosToPhone(db,
        fetch: (u) async {
          fetched.add(u.path);
          return u.path.endsWith('broken.jpg') ? null : Uint8List(3);
        },
        write: (rel, bytes) async => written[rel] = bytes);
    expect(moved, 1);
    final maya = await pic('maya');
    expect(isLocalPhotoRef(maya), isTrue);
    final rel = localPhotoRelativePath(maya)!;
    expect(rel, startsWith('players/maya/'));
    expect(rel, endsWith('.png'));
    expect(written.keys, [rel]);
    // A failed download keeps the link, a local photo and no photo are left.
    expect(await pic('jo'), 'https://x/storage/v1/object/public/p/broken.jpg');
    expect(await pic('sam'), 'local-photo:players/sam/already.jpg');
    expect(await pic('nopic'), isNull);
    expect(fetched.length, 2);
  });

  test('a download that throws keeps the link and the rest continue',
      () async {
    final moved = await copyLinkedPhotosToPhone(db,
        fetch: (u) async {
          if (u.path.endsWith('a.png')) throw Exception('offline');
          return Uint8List(3);
        },
        write: (_, __) async {});
    expect(moved, 1);
    expect(await pic('maya'), 'https://x/storage/v1/object/public/p/a.png');
    expect(isLocalPhotoRef(await pic('jo')), isTrue);
  });
}
