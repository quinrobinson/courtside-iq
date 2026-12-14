// Local row source - local-first LF9
//
// Answers [RowQuery]s from the on-device database, returning rows shaped the
// way Supabase returns them, so the data files' mapping code reads both
// without knowing which it got:
//
// - `user_id` filters are DROPPED. There is no user_id on the phone; every row
//   belongs to the phone's owner.
// - JSON columns come back decoded (Supabase returns jsonb as a Map).
// - Boolean columns come back as bool (SQLite stores 0/1).
// - Sorting puts blanks last in both directions and ignores letter case,
//   matching how Supabase sorts the app's text columns.
// - `player_positions_list` and `event_types_list` are served from the lists
//   built into the app (reference_lists.dart), not from tables.
//
// Pure Dart: sqflite_common only, so tests run it with sqflite_common_ffi.

import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import '../reference_lists.dart';
import 'row_source.dart';

class LocalRowSource extends RowSource {
  const LocalRowSource(this._open);

  /// Returns the open database. A function so the app can open lazily and
  /// tests can hand in their own.
  final Future<DatabaseExecutor> Function() _open;

  @override
  bool get isLocal => true;

  /// Everything the app may read. A name not listed is refused, so a typo
  /// fails loudly in a test instead of quietly returning nothing.
  static const Set<String> readableTables = {
    'players',
    'games',
    'player_game_stats',
    'stat_events',
    'player_teams',
    'game_events',
    'player_development_insights',
    'player_trend_snapshots',
    'player_profile_view',
    'v_player_game_stats',
    'player_positions_list',
    'event_types_list',
  };

  /// Columns stored as JSON text. In `v_player_game_stats` the column named
  /// `game_insights` is different: there it is the insight's text, as the
  /// Supabase view defines it.
  static const Set<String> _jsonColumns = {
    'game_insights',
    'game_insights_json',
    'insight_json',
    'attributes',
    'clip_ref',
  };

  static const Set<String> _boolColumns = {'game_live'};

  static final RegExp _identifier = RegExp(r'^[a-z_][a-z0-9_]*$');

  @override
  Future<List<Map<String, dynamic>>> select(RowQuery q) async {
    if (!readableTables.contains(q.table)) {
      throw ArgumentError.value(q.table, 'table', 'not readable locally');
    }
    final columns = q.columnList;
    for (final c in [
      ...columns,
      ...q.eq.keys,
      ...q.isNull,
      ?q.inColumn,
      ?q.orderBy,
    ]) {
      if (!_identifier.hasMatch(c)) {
        throw ArgumentError.value(c, 'column', 'not a column name');
      }
    }

    if (q.table == 'player_positions_list' || q.table == 'event_types_list') {
      return _reference(q, columns);
    }

    final insightText =
        q.table == 'v_player_game_stats' && columns.contains('game_insights');

    final select = [
      for (final c in columns)
        insightText && c == 'game_insights'
            ? 'game_insights_json AS game_insights'
            : c,
    ].join(', ');

    final where = <String>[];
    final args = <Object?>[];
    for (final e in q.eq.entries) {
      if (e.key == 'user_id') continue;
      where.add('${e.key} = ?');
      final v = e.value;
      args.add(v is bool ? (v ? 1 : 0) : v);
    }
    for (final c in q.isNull) {
      where.add('$c IS NULL');
    }
    if (q.inColumn != null) {
      if (q.inValues.isEmpty) return [];
      where.add(
        '${q.inColumn} IN (${List.filled(q.inValues.length, '?').join(', ')})',
      );
      args.addAll(q.inValues);
    }

    final sql = StringBuffer('SELECT $select FROM ${q.table}');
    if (where.isNotEmpty) sql.write(' WHERE ${where.join(' AND ')}');
    if (q.orderBy != null) {
      final col = q.orderBy!;
      sql.write(
        ' ORDER BY $col IS NULL, $col COLLATE NOCASE '
        '${q.ascending ? 'ASC' : 'DESC'}',
      );
    }
    if (q.limit != null) sql.write(' LIMIT ${q.limit}');

    final db = await _open();
    final raw = await db.rawQuery(sql.toString(), args);
    return [
      for (final r in raw)
        {
          for (final e in r.entries)
            e.key: _shape(e.key, e.value, insightText: insightText),
        },
    ];
  }

  static Object? _shape(
    String column,
    Object? value, {
    required bool insightText,
  }) {
    if (value == null) return null;
    if (_boolColumns.contains(column) && value is int) return value != 0;
    if (_jsonColumns.contains(column) && value is String) {
      Object? decoded;
      try {
        decoded = jsonDecode(value);
      } on FormatException {
        return null;
      }
      if (insightText && column == 'game_insights') {
        return decoded is Map ? decoded['text'] : null;
      }
      return decoded;
    }
    return value;
  }

  static List<Map<String, dynamic>> _reference(
    RowQuery q,
    List<String> columns,
  ) {
    final positions = q.table == 'player_positions_list';
    final source = positions ? kPlayerPositions : kStoredEventTypes;
    final rows = [
      for (final r in source)
        positions
            ? {'id': r.id, 'position_name': r.name}
            : {'id': r.id, 'name': r.name},
    ];
    if (q.orderBy == 'id' && !q.ascending) {
      rows.sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
    }
    return [
      for (final r in rows) {for (final c in columns) c: r[c]},
    ];
  }
}
