// Supabase row source - local-first LF9
//
// Answers [RowQuery]s from Supabase with exactly the calls the data files made
// before LF9: select, then filters (eq, is null, in), then order and limit.
// With the local-first switch off this is the only source, so the live app's
// reads are unchanged.

import '/courtside_iq/local_store/row_source.dart';
import 'supabase.dart';

class SupabaseRowSource extends RowSource {
  const SupabaseRowSource();

  @override
  bool get isLocal => false;

  @override
  Future<List<Map<String, dynamic>>> select(RowQuery q) async {
    PostgrestFilterBuilder<PostgrestList> f = SupaFlow.client
        .from(q.table)
        .select(q.columns);
    for (final e in q.eq.entries) {
      f = f.eq(e.key, e.value);
    }
    for (final c in q.isNull) {
      f = f.filter(c, 'is', null);
    }
    if (q.inColumn != null) {
      f = f.inFilter(q.inColumn!, q.inValues);
    }
    PostgrestTransformBuilder<PostgrestList> t = f;
    if (q.orderBy != null) {
      t = t.order(q.orderBy!, ascending: q.ascending);
    }
    if (q.limit != null) {
      t = t.limit(q.limit!);
    }
    final rows = await t;
    return [for (final r in rows) Map<String, dynamic>.from(r)];
  }
}
