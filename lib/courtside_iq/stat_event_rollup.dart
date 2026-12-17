// Stat event rollup - local-first LF8
//
// Dart port of `v_stat_event_rollup` and the `pgs_derive_from_events` trigger
// (migrations 20260922000000 and 20260927000000). On Supabase those keep a
// game's box score equal to its play-by-play. On the phone this function does.
//
// THE RULE (unchanged from G1.14): for a game and player with ANY stat_events
// rows, the 17 box-score fields are whatever the confirmed, unmerged events
// add up to, full stop. With no events at all, the stored totals stand: that
// is every game logged before play-by-play existed.
//
// "Any events" means any row in any status. A game whose every tap was taken
// back has events and has zero totals.
//
// Pure Dart: no Flutter, no Supabase.

/// The 17 box-score columns of `player_game_stats` the events decide.
const List<String> kDerivedStatColumns = [
  'points',
  'fg_made',
  'fg_attempt',
  'two_made',
  'two_attempt',
  'three_made',
  'three_attempt',
  'ft_made',
  'ft_attempt',
  'off_reb',
  'def_reb',
  'assist',
  'steal',
  'turnover',
  'block',
  'off_foul',
  'def_foul',
];

/// The parts of a stat_events row the rollup reads.
class RollupEvent {
  const RollupEvent({
    required this.eventType,
    this.status = 'confirmed',
    this.merged = false,
  });

  /// `stat_events.event_type`, e.g. 'two_made'.
  final String eventType;

  /// `stat_events.status`. Only 'confirmed' counts.
  final String status;

  /// True when `stat_events.merged_into` is set. Merged rows never count.
  final bool merged;

  /// From a local database row.
  factory RollupEvent.fromRow(Map<String, Object?> row) => RollupEvent(
        eventType: row['event_type'] as String,
        status: (row['status'] as String?) ?? 'confirmed',
        merged: row['merged_into'] != null,
      );
}

/// The 17 box-score fields the events add up to.
///
/// Mirrors v_stat_event_rollup exactly: attempts are made plus missed (never
/// stored separately), FIELD GOALS ARE TWOS AND THREES (free throws are not
/// field goals), and points are derived from makes.
Map<String, int> rollupStatEvents(Iterable<RollupEvent> events) {
  final n = <String, int>{};
  for (final e in events) {
    if (e.status != 'confirmed' || e.merged) continue;
    n[e.eventType] = (n[e.eventType] ?? 0) + 1;
  }
  int c(String type) => n[type] ?? 0;

  final twoMade = c('two_made');
  final threeMade = c('three_made');
  final ftMade = c('ft_made');
  return {
    'points': twoMade * 2 + threeMade * 3 + ftMade,
    'fg_made': twoMade + threeMade,
    'fg_attempt':
        twoMade + c('two_missed') + threeMade + c('three_missed'),
    'two_made': twoMade,
    'two_attempt': twoMade + c('two_missed'),
    'three_made': threeMade,
    'three_attempt': threeMade + c('three_missed'),
    'ft_made': ftMade,
    'ft_attempt': ftMade + c('ft_missed'),
    'off_reb': c('off_reb'),
    'def_reb': c('def_reb'),
    'assist': c('assist'),
    'steal': c('steal'),
    'turnover': c('turnover'),
    'block': c('block'),
    'off_foul': c('off_foul'),
    'def_foul': c('def_foul'),
  };
}

/// A `player_game_stats` row with the events' totals applied, exactly as the
/// `pgs_derive_from_events` trigger does on every insert and update.
///
/// [events] must be ALL of this game and player's events, in every status.
/// When there are none the row comes back unchanged.
Map<String, Object?> deriveStatsRow(
  Map<String, Object?> statsRow,
  List<RollupEvent> events,
) {
  if (events.isEmpty) return statsRow;
  return {...statsRow, ...rollupStatEvents(events)};
}

/// True when any of the 17 box-score fields differ between two rows.
///
/// The local twin of the check in `pgs_refresh_snapshot_on_change`: a game's
/// trend snapshot is only rebuilt when its totals really changed.
bool derivedStatsChanged(Map<String, Object?> a, Map<String, Object?> b) {
  for (final col in kDerivedStatColumns) {
    if (a[col] != b[col]) return true;
  }
  return false;
}
