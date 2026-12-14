import 'package:supabase_flutter/supabase_flutter.dart' hide Provider;
import '/flutter_flow/flutter_flow_util.dart';

export 'database/database.dart';
export 'storage/storage.dart';

// TEMPORARY dev flag: dev builds target a separate test Supabase project so
// in-progress changes don't touch the live App Store / Play Store app. Using an
// explicit const (not kDebugMode) so `--release` local builds also hit test.
//
// ============================================================================
//  TRUE ON THIS BRANCH ONLY (gate-1-tracker-events). MUST BE FALSE TO SHIP.
// ============================================================================
//
// Flipped 2026-09-15 for the G1.10 tracker dual-write. That work makes EVERY
// TAP A SAVED PLAY, so pointed at prod a development session writes fake
// events into real families' games - 256 players, 397 games, 7 paying
// subscribers - interleaved with their real ones and with no clean way back
// out. The schema risk is nil; the data-pollution risk is not.
//
// 4.22 set this to `false` to cut 2.0.0. It goes back to `false` before this
// branch merges anywhere that ships.
const bool _kUseTestSupabase = false;

const _kProdSupabaseUrl = 'https://ejwgxsszmfabujdqxxdz.supabase.co';
const _kProdSupabaseAnonKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImVqd2d4c3N6bWZhYnVqZHF4eGR6Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3MzkyMjkyNTksImV4cCI6MjA1NDgwNTI1OX0.YMMB1zNX2REs_T1Fa39ibsxxDGJzElsc7zLW8fnk7U8';
const _kTestSupabaseUrl = 'https://yihmccmyijtyrffpzstb.supabase.co';
const _kTestSupabaseAnonKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InlpaG1jY215aWp0eXJmZnB6c3RiIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzY1NjM5OTQsImV4cCI6MjA5MjEzOTk5NH0.t2UR1uxmojNiL9sn0vVxtDbwf46_ODZwKqDgX9xt9Io';

final String _kSupabaseUrl =
    _kUseTestSupabase ? _kTestSupabaseUrl : _kProdSupabaseUrl;
final String _kSupabaseAnonKey =
    _kUseTestSupabase ? _kTestSupabaseAnonKey : _kProdSupabaseAnonKey;

/// Whether this build talks to the TEST project. Read by developer tools
/// that must never touch prod (the local-first copy-down).
bool get kUsingTestSupabase => _kUseTestSupabase;

class SupaFlow {
  SupaFlow._();

  static SupaFlow? _instance;
  static SupaFlow get instance => _instance ??= SupaFlow._();

  final _supabase = Supabase.instance.client;
  static SupabaseClient get client => instance._supabase;

  static Future initialize() => Supabase.initialize(
        url: _kSupabaseUrl,
        headers: {
          'X-Client-Info': 'flutterflow',
        },
        anonKey: _kSupabaseAnonKey,
        debug: false,
        authOptions:
            FlutterAuthClientOptions(authFlowType: AuthFlowType.implicit),
      );
}
