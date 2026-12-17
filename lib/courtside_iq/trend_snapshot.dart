// Rolling 5-game trend snapshot - local-first LF8
//
// Dart port of `compute_trend_snapshot` (migration 20260420000003). On
// Supabase a trigger writes one snapshot per game; the player-level narrative
// and the 5-game story read them. On the phone, this function computes them.
//
// THIS IS A FAITHFUL PORT, not a cleanup. Two behaviours differ from rules
// elsewhere in the app and are kept on purpose, so a parent's numbers do not
// shift on the day their data moves to the phone. Each is a separate decision
// (local-first plan, section 7):
//
//  1. UNKNOWN AGE COUNTS AS 12 (the 11U-13U band). Everywhere else the app
//     shows no age-relative rating without a birth date
//     (20260721000000_age_band_null_when_unknown).
//  2. "GAMES ABOVE SOLID/GOOD/ELITE" COUNT ANY GAME WITH A SHOT. The rolling
//     PPSA only averages games with at least kPpsaMinAttempts shots, but the
//     tier counts include a 1-for-1 game.
//
// Window: the as-of game and the four games logged before it (by created_at).
// Fewer than 5 games up to the as-of game means no snapshot at all.
//
// Pure Dart: no Flutter, no Supabase.

import 'metrics_config.dart';

/// The parts of a game the snapshot reads: `games.created_at` plus the
/// `player_game_stats` totals.
class SnapshotGame {
  const SnapshotGame({
    required this.gameId,
    required this.createdAt,
    this.points = 0,
    this.fgAttempt = 0,
    this.ftAttempt = 0,
    this.assist = 0,
    this.turnover = 0,
    this.steal = 0,
    this.block = 0,
    this.offReb = 0,
    this.defReb = 0,
  });

  final String gameId;
  final DateTime createdAt;
  final int points;
  final int fgAttempt;
  final int ftAttempt;
  final int assist;
  final int turnover;
  final int steal;
  final int block;
  final int offReb;
  final int defReb;

  int get shots => fgAttempt + ftAttempt;

  /// Points per shot attempt, or null when no shot was taken.
  double? get ppsa => shots > 0 ? points / shots : null;

  double get disrupt =>
      steal * kDisruptWeightSteals +
      block * kDisruptWeightBlocks +
      offReb * kDisruptWeightOreb +
      defReb * kDisruptWeightDreb;
}

/// One row of `player_trend_snapshots`, minus ids and timestamps.
class TrendSnapshotValues {
  const TrendSnapshotValues({
    required this.rollingPpsa,
    required this.rollingAstTovRatio,
    required this.rollingAssistsPerGame,
    required this.rollingDisruptScore,
    required this.rollingPointsPerGame,
    required this.ppsaGamesAboveSolid,
    required this.ppsaGamesAboveGood,
    required this.ppsaGamesAboveElite,
    required this.trendDirectionPpsa,
  });

  final double? rollingPpsa;
  final double? rollingAstTovRatio;
  final double rollingAssistsPerGame;
  final double rollingDisruptScore;
  final double rollingPointsPerGame;
  final int ppsaGamesAboveSolid;
  final int ppsaGamesAboveGood;
  final int ppsaGamesAboveElite;

  /// 'improving', 'stable' or 'declining'.
  final String trendDirectionPpsa;

  static const int gamesInWindow = 5;

  /// The value columns of a `player_trend_snapshots` row.
  Map<String, Object?> toRow() => {
        'games_in_window': gamesInWindow,
        'rolling_ppsa': rollingPpsa,
        'rolling_ast_tov_ratio': rollingAstTovRatio,
        'rolling_assists_per_game': rollingAssistsPerGame,
        'rolling_disrupt_score': rollingDisruptScore,
        'rolling_points_per_game': rollingPointsPerGame,
        'ppsa_games_above_solid': ppsaGamesAboveSolid,
        'ppsa_games_above_good': ppsaGamesAboveGood,
        'ppsa_games_above_elite': ppsaGamesAboveElite,
        'trend_direction_ppsa': trendDirectionPpsa,
      };
}

/// How far the rolling PPSA must move from the last snapshot to count as
/// improving or declining.
const double kTrendDirectionDelta = 0.05;

/// Age used when the player has no birth date (see note 1 at the top).
const int kSnapshotUnknownAgeYears = 12;

/// Whole years between [birthDate] and [at], as Postgres `age()` computes
/// them with the birth date taken as midnight UTC.
int ageInYearsAt(DateTime birthDate, DateTime at) {
  final t = at.toUtc();
  var years = t.year - birthDate.year;
  if (t.month < birthDate.month ||
      (t.month == birthDate.month && t.day < birthDate.day)) {
    years--;
  }
  return years;
}

/// The SQL function's age bands: up to 10, up to 13, older.
AgeBand snapshotBandForAge(int years) => years <= 10
    ? AgeBand.u10
    : years <= 13
        ? AgeBand.u13
        : AgeBand.u18;

/// The snapshot for [asOfGameId], or null when there is none to make: the game
/// is not in [games], or fewer than 5 games were logged up to it.
///
/// [games] is every game of the player's (any order). [priorRollingPpsa] is
/// `rolling_ppsa` of the player's most recently written snapshot before this
/// one, or null when there is none.
TrendSnapshotValues? computeTrendSnapshot({
  required List<SnapshotGame> games,
  required String asOfGameId,
  required DateTime? birthDate,
  required double? priorRollingPpsa,
}) {
  SnapshotGame? asOf;
  for (final g in games) {
    if (g.gameId == asOfGameId) asOf = g;
  }
  if (asOf == null) return null;

  final upTo = [
    for (final g in games)
      if (!g.createdAt.isAfter(asOf.createdAt)) g,
  ];
  if (upTo.length < TrendSnapshotValues.gamesInWindow) return null;

  // Newest first. SQL leaves equal timestamps in no particular order; the id
  // tie-break only makes the phone's choice repeatable.
  upTo.sort((a, b) {
    final byTime = b.createdAt.compareTo(a.createdAt);
    return byTime != 0 ? byTime : b.gameId.compareTo(a.gameId);
  });
  final window = upTo.take(TrendSnapshotValues.gamesInWindow).toList();

  final efficient = [
    for (final g in window)
      if (g.shots >= kPpsaMinAttempts) g.ppsa!,
  ];
  final rollingPpsa = efficient.isEmpty
      ? null
      : efficient.reduce((a, b) => a + b) / efficient.length;

  final totalAst = window.fold<int>(0, (s, g) => s + g.assist);
  final totalTov = window.fold<int>(0, (s, g) => s + g.turnover);
  double avg(num Function(SnapshotGame) f) =>
      window.fold<num>(0, (s, g) => s + f(g)) / window.length;

  var solid = 0, good = 0, elite = 0;
  for (final g in window) {
    final ppsa = g.ppsa;
    if (ppsa == null) continue;
    final years = birthDate == null
        ? kSnapshotUnknownAgeYears
        : ageInYearsAt(birthDate, g.createdAt);
    final t = kPpsaThresholds[snapshotBandForAge(years)]!;
    if (ppsa >= t.solidMin) solid++;
    if (ppsa >= t.goodMin) good++;
    if (ppsa >= t.eliteMin) elite++;
  }

  return TrendSnapshotValues(
    rollingPpsa: rollingPpsa,
    rollingAstTovRatio: totalTov == 0 ? null : totalAst / totalTov,
    rollingAssistsPerGame: avg((g) => g.assist),
    rollingDisruptScore: avg((g) => g.disrupt),
    rollingPointsPerGame: avg((g) => g.points),
    ppsaGamesAboveSolid: solid,
    ppsaGamesAboveGood: good,
    ppsaGamesAboveElite: elite,
    trendDirectionPpsa: trendDirection(rollingPpsa, priorRollingPpsa),
  );
}

/// 'improving', 'stable' or 'declining', as the SQL function decides it.
String trendDirection(double? current, double? prior) {
  if (current == null || prior == null) return 'stable';
  final d = current - prior;
  if (d > kTrendDirectionDelta) return 'improving';
  if (d < -kTrendDirectionDelta) return 'declining';
  return 'stable';
}
