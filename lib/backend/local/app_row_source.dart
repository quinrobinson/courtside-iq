// The app's row source - local-first LF9
//
// The one place that decides where screens read from: Supabase while the
// local-first switch is off (the live app), the on-device database when it is
// on. Data files take an optional RowSource so tests can hand in their own.

import '/backend/supabase/supabase_row_source.dart';
import '/courtside_iq/local_store/local_row_source.dart';
import '/courtside_iq/local_store/row_source.dart';
import 'local_database.dart';
import 'local_first_flag.dart';

final RowSource _local = LocalRowSource(() => LocalDatabase.instance);

/// Where screens read from right now.
RowSource get appRowSource => kLocalFirst ? _local : const SupabaseRowSource();
