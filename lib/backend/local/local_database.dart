// Local database access - local-first LF7
//
// The one place the app opens the on-device database. The schema and its rules
// live in `lib/courtside_iq/local_store/local_schema.dart` (pure Dart, tested on
// a computer); this file only decides WHERE the file lives and keeps a single
// shared connection.

import 'package:sqflite/sqflite.dart';
import 'package:synchronized/synchronized.dart';

import '/courtside_iq/local_store/local_schema.dart';

class LocalDatabase {
  LocalDatabase._();

  static Database? _db;
  static final _lock = Lock();

  /// The shared connection, opened (and created or upgraded) on first use.
  static Future<Database> get instance async {
    final open = _db;
    if (open != null && open.isOpen) return open;
    return _lock.synchronized(() async {
      final again = _db;
      if (again != null && again.isOpen) return again;
      final path = '${await getDatabasesPath()}/$kLocalDatabaseName';
      return _db = await databaseFactory.openDatabase(
        path,
        options: localOpenOptions(),
      );
    });
  }

  /// Closes the connection. Only "delete all my data" and tests need this.
  static Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
