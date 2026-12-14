// Local database schema - local-first LF7
//
// The on-device copy of a parent's data. It mirrors the Supabase tables the app
// reads and writes (shapes and rules taken from PROD on 2026-12-14), with these
// deliberate differences:
//
// - NO user_id COLUMNS. Every row on the phone belongs to the phone's owner.
//   There is nothing to scope by, so nothing to get wrong.
// - TYPES are SQLite's: uuid -> TEXT, timestamptz -> TEXT (see
//   [toStoredTimestamp]), date -> TEXT 'yyyy-mm-dd', boolean -> INTEGER 0/1,
//   jsonb -> TEXT holding JSON, numeric -> REAL.
// - game_events (tournaments/seasons) is deleted with its player. On prod it has
//   no foreign key, so those rows are orphaned when a player goes; nobody can
//   see them, but there is no reason to keep them on a phone.
// - local_meta is new: small key/value facts about this install (schema
//   bookkeeping, and later the migration state and the kept RevenueCat id).
//
// NAMING: `game_events` means TOURNAMENTS/SEASONS. The per-play table is
// `stat_events`. Never conflate them.
//
// Pure Dart: imports sqflite_common (no Flutter, no Supabase), so tests can open
// it with sqflite_common_ffi on a computer.

import 'package:sqflite_common/sqlite_api.dart';

/// Bump when the schema changes, and add the step to [kLocalMigrations].
const int kLocalSchemaVersion = 1;

/// The file name under the app's databases directory.
const String kLocalDatabaseName = 'courtside_iq.db';

/// Every timestamp is stored in ONE format, UTC with milliseconds and a 'Z',
/// e.g. `2026-12-14T16:55:42.123Z`. One format means text order is time order,
/// so `ORDER BY created_at` works without parsing. Anything written to the local
/// database (including rows copied down from Supabase, whose format differs)
/// must go through this.
String toStoredTimestamp(DateTime t) {
  final u = t.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  String three(int n) => n.toString().padLeft(3, '0');
  return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}'
      'T${two(u.hour)}:${two(u.minute)}:${two(u.second)}.${three(u.millisecond)}Z';
}

/// SQL default producing the same format as [toStoredTimestamp].
const String _now = "(strftime('%Y-%m-%dT%H:%M:%fZ','now'))";

/// The statements that build a fresh database at [kLocalSchemaVersion].
const List<String> kLocalCreateStatements = [
  '''
  CREATE TABLE players (
    id                 TEXT PRIMARY KEY NOT NULL,
    created_at         TEXT NOT NULL DEFAULT $_now,
    first_name         TEXT NOT NULL,
    last_name          TEXT,
    player_position    TEXT NOT NULL,
    team_name          TEXT,
    player_profile_pic TEXT,
    birth_date         TEXT
  )''',
  '''
  CREATE TABLE games (
    id               TEXT PRIMARY KEY NOT NULL,
    created_at       TEXT NOT NULL DEFAULT $_now,
    opponent_team    TEXT,
    game_live        INTEGER NOT NULL DEFAULT 0 CHECK (game_live IN (0, 1)),
    player_id        TEXT REFERENCES players(id) ON UPDATE CASCADE ON DELETE CASCADE,
    player_team_name TEXT,
    event_name       TEXT,
    event_type       TEXT,
    started_at       TEXT,
    ended_at         TEXT
  )''',
  'CREATE INDEX games_player_idx ON games (player_id, created_at)',
  '''
  CREATE TABLE player_game_stats (
    id            TEXT PRIMARY KEY NOT NULL,
    game_id       TEXT NOT NULL REFERENCES games(id) ON UPDATE CASCADE ON DELETE CASCADE,
    player_id     TEXT NOT NULL REFERENCES players(id) ON UPDATE CASCADE ON DELETE CASCADE,
    points        INTEGER DEFAULT 0,
    fg_made       INTEGER DEFAULT 0,
    fg_attempt    INTEGER DEFAULT 0,
    two_made      INTEGER DEFAULT 0,
    two_attempt   INTEGER DEFAULT 0,
    three_made    INTEGER DEFAULT 0,
    three_attempt INTEGER DEFAULT 0,
    ft_made       INTEGER DEFAULT 0,
    ft_attempt    INTEGER DEFAULT 0,
    off_reb       INTEGER DEFAULT 0,
    def_reb       INTEGER DEFAULT 0,
    assist        INTEGER DEFAULT 0,
    steal         INTEGER DEFAULT 0,
    turnover      INTEGER DEFAULT 0,
    block         INTEGER DEFAULT 0,
    off_foul      INTEGER DEFAULT 0,
    def_foul      INTEGER DEFAULT 0,
    game_insights TEXT
  )''',
  'CREATE INDEX player_game_stats_player_idx ON player_game_stats (player_id)',
  'CREATE INDEX player_game_stats_game_idx ON player_game_stats (game_id)',
  '''
  CREATE TABLE stat_events (
    id          TEXT PRIMARY KEY NOT NULL,
    game_id     TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
    player_id   TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    event_type  TEXT NOT NULL CHECK (event_type IN (
                  'two_made', 'two_missed', 'three_made', 'three_missed',
                  'ft_made', 'ft_missed', 'off_reb', 'def_reb', 'assist',
                  'steal', 'block', 'turnover', 'off_foul', 'def_foul')),
    sequence_no INTEGER NOT NULL CHECK (sequence_no > 0),
    recorded_at TEXT NOT NULL DEFAULT $_now,
    elapsed_ms  INTEGER,
    source      TEXT NOT NULL DEFAULT 'parent_tap'
                  CHECK (source IN ('parent_tap', 'video_derived')),
    status      TEXT NOT NULL DEFAULT 'confirmed'
                  CHECK (status IN ('confirmed', 'suggested', 'dismissed', 'voided')),
    confidence  REAL CHECK (confidence IS NULL OR (confidence >= 0 AND confidence <= 1)),
    attributes  TEXT NOT NULL DEFAULT '{}',
    clip_ref    TEXT,
    merged_into TEXT REFERENCES stat_events(id) ON DELETE SET NULL,
    created_at  TEXT NOT NULL DEFAULT $_now,
    UNIQUE (game_id, sequence_no)
  )''',
  'CREATE INDEX stat_events_game_player_idx ON stat_events (game_id, player_id)',
  'CREATE INDEX stat_events_player_type_time_idx '
      'ON stat_events (player_id, event_type, recorded_at)',
  '''
  CREATE TABLE player_teams (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    created_at TEXT NOT NULL DEFAULT $_now,
    team_name  TEXT,
    player_id  TEXT REFERENCES players(id) ON UPDATE CASCADE ON DELETE CASCADE
  )''',
  'CREATE INDEX player_teams_player_idx ON player_teams (player_id)',
  '''
  CREATE TABLE game_events (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    created_at TEXT NOT NULL DEFAULT $_now,
    event_name TEXT,
    event_type TEXT,
    player_id  TEXT REFERENCES players(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX game_events_player_idx ON game_events (player_id)',
  '''
  CREATE TABLE player_development_insights (
    id                   TEXT PRIMARY KEY NOT NULL,
    player_id            TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    generated_at_game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
    games_included_count INTEGER NOT NULL,
    insight_json         TEXT,
    model                TEXT NOT NULL,
    prompt_version       TEXT NOT NULL,
    created_at           TEXT NOT NULL DEFAULT $_now,
    UNIQUE (player_id, generated_at_game_id)
  )''',
  'CREATE INDEX player_development_insights_player_created_idx '
      'ON player_development_insights (player_id, created_at DESC)',
  '''
  CREATE TABLE player_trend_snapshots (
    id                       TEXT PRIMARY KEY NOT NULL,
    player_id                TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    as_of_game_id            TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
    games_in_window          INTEGER NOT NULL DEFAULT 5,
    rolling_ppsa             REAL,
    rolling_ast_tov_ratio    REAL,
    rolling_assists_per_game REAL,
    rolling_disrupt_score    REAL,
    rolling_points_per_game  REAL,
    ppsa_games_above_solid   INTEGER,
    ppsa_games_above_good    INTEGER,
    ppsa_games_above_elite   INTEGER,
    trend_direction_ppsa     TEXT CHECK (trend_direction_ppsa IN ('improving', 'stable', 'declining')),
    created_at               TEXT NOT NULL DEFAULT $_now,
    UNIQUE (player_id, as_of_game_id)
  )''',
  'CREATE INDEX player_trend_snapshots_player_created_idx '
      'ON player_trend_snapshots (player_id, created_at DESC)',
  '''
  CREATE TABLE local_meta (
    key   TEXT PRIMARY KEY NOT NULL,
    value TEXT
  )''',
];

/// Upgrade steps: `kLocalMigrations[n]` takes a database from version n-1 to n.
/// Empty until the first change after version 1. Never edit a shipped step;
/// add a new one.
const Map<int, List<String>> kLocalMigrations = {};

/// Open options for the local database. The app passes these to sqflite's
/// factory; tests pass them to sqflite_common_ffi's, so both run the same code.
OpenDatabaseOptions localOpenOptions() => OpenDatabaseOptions(
      version: kLocalSchemaVersion,
      // Foreign keys are OFF by default in SQLite and must be switched on for
      // every connection, or none of the cascades above happen.
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        final batch = db.batch();
        for (final sql in kLocalCreateStatements) {
          batch.execute(sql);
        }
        await batch.commit(noResult: true);
      },
      onUpgrade: (db, from, to) async {
        for (var v = from + 1; v <= to; v++) {
          final steps = kLocalMigrations[v];
          if (steps == null) {
            throw StateError('No local migration to schema version $v');
          }
          for (final sql in steps) {
            await db.execute(sql);
          }
        }
      },
      onDowngrade: (db, from, to) => throw StateError(
          'Local database is version $from, newer than this app ($to). '
          'Refusing to open it rather than lose data.'),
    );
