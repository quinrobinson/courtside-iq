// Row source - local-first LF9
//
// Every screen's data file used to fetch with a Supabase query and then map the
// rows. Local-first keeps the MAPPING exactly as it is and swaps only the
// FETCH: a data file describes its read as a [RowQuery], and a [RowSource]
// answers it, from Supabase (switch off) or from the phone (switch on).
//
// The query vocabulary is deliberately the handful of shapes the app actually
// uses: pick columns, equality filters, "is null", one "in list" filter, one
// sort, and a limit. Anything else should be a conscious addition here, not a
// workaround in a data file.
//
// Pure Dart: no Flutter, no Supabase.

/// One read: which table or view, which columns, how to filter and sort.
class RowQuery {
  const RowQuery(
    this.table,
    this.columns, {
    this.eq = const {},
    this.isNull = const [],
    this.inColumn,
    this.inValues = const [],
    this.orderBy,
    this.ascending = true,
    this.limit,
  });

  /// Table or view name, e.g. 'v_player_game_stats'.
  final String table;

  /// Comma-separated column names, as written in a Supabase `select`.
  final String columns;

  /// `column = value` filters, all of which must hold.
  final Map<String, Object> eq;

  /// Columns that must be null.
  final List<String> isNull;

  /// `column IN (values)`. An empty [inValues] matches nothing.
  final String? inColumn;
  final List<Object> inValues;

  /// One sort column. Blanks sort last in both directions, as Supabase sorts.
  final String? orderBy;
  final bool ascending;

  final int? limit;

  /// The column names, trimmed.
  List<String> get columnList => [
    for (final c in columns.split(','))
      if (c.trim().isNotEmpty) c.trim(),
  ];

  RowQuery withLimit(int n) => RowQuery(
    table,
    columns,
    eq: eq,
    isNull: isNull,
    inColumn: inColumn,
    inValues: inValues,
    orderBy: orderBy,
    ascending: ascending,
    limit: n,
  );
}

/// Answers [RowQuery]s.
abstract class RowSource {
  const RowSource();

  /// True for the on-device database. Data files use this to skip the
  /// signed-in check, which means nothing when the data is on the phone.
  bool get isLocal;

  Future<List<Map<String, dynamic>>> select(RowQuery query);

  /// The first row, or null when there is none. Supabase's `maybeSingle`.
  Future<Map<String, dynamic>?> selectOne(RowQuery query) async {
    final rows = await select(query.withLimit(1));
    return rows.isEmpty ? null : rows.first;
  }
}
