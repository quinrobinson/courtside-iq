// Developer copy-down - local-first LF9 (PR 5)
//
// Fills the phone with the signed-in TEST account's data, for the LF10 device
// check. Runs at launch, once, and only when ALL of these hold:
//
// - a debug build (never a store build: kDebugMode is false there),
// - the local-first switch is on (--dart-define=LOCAL_FIRST=true),
// - the copy switch is on (--dart-define=LOCAL_FIRST_COPY_DOWN=true),
// - the app points at the TEST Supabase project, never prod,
// - an account is signed in.
//
// It REPLACES whatever is on the phone with that account's data. No screen:
// the result goes to the debug console.

import 'package:flutter/foundation.dart';

import '/backend/supabase/supabase.dart';
import '/backend/supabase/supabase_row_source.dart';
import '/courtside_iq/local_store/copy_down.dart';
import 'local_database.dart';
import 'local_first_flag.dart';

const bool kLocalFirstCopyDown = bool.fromEnvironment('LOCAL_FIRST_COPY_DOWN');

Future<void> maybeRunDevCopyDown() async {
  if (!kDebugMode || !kLocalFirst || !kLocalFirstCopyDown) return;
  if (!kUsingTestSupabase) {
    debugPrint(
      '[copy-down] refused: the app points at PROD. '
      'Set _kUseTestSupabase = true in lib/backend/supabase/supabase.dart.',
    );
    return;
  }
  final uid = SupaFlow.client.auth.currentUser?.id;
  if (uid == null) {
    debugPrint(
      '[copy-down] skipped: no account signed in. '
      'Sign in, then restart the app.',
    );
    return;
  }
  try {
    final counts = await copyDown(
      remote: const SupabaseRowSource(),
      db: await LocalDatabase.instance,
      userId: uid,
    );
    debugPrint('[copy-down] done: $counts');
  } catch (e) {
    debugPrint('[copy-down] failed, phone unchanged: $e');
  }
}
