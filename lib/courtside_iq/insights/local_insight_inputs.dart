// Insight inputs from rows in the on-device database - local-first LF13.
//
// The same facts the Edge Functions read from Supabase, built from local rows:
// the stats row and the player for a game note, the latest trend snapshot for
// the player story. Pure Dart, so the rules are tested without a database.

import '/courtside_iq/insight_prompts.dart';
import '/courtside_iq/trend_snapshot.dart';

/// Games a player needs before the story unlocks (MIN_GAMES in
/// generate-player-insight).
const int kStoryMinGames = 5;

/// The age band label as getAgeBand in _shared/metrics.ts gives it, or null
/// without a birth date (no age-relative rating is claimed then).
String? ageBandLabel(String? birthDate, DateTime now) {
  if (birthDate == null || birthDate.trim().isEmpty) return null;
  final birth = DateTime.tryParse(birthDate.trim());
  if (birth == null) return null;
  final years = ageInYearsAt(
    DateTime.utc(birth.year, birth.month, birth.day),
    now,
  );
  if (years <= 10) return '8U-10U';
  if (years <= 13) return '11U-13U';
  return '14U-18U';
}

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
double? _double(Object? v) => (v as num?)?.toDouble();

String _firstName(Map<String, Object?> player) {
  final name = (player['first_name'] as String?)?.trim();
  return (name == null || name.isEmpty) ? 'your player' : name;
}

/// A game note's facts from its `player_game_stats` row and its `players` row.
GameInsightInput gameInsightInputFromRows({
  required Map<String, Object?> stats,
  required Map<String, Object?> player,
  required DateTime now,
}) => GameInsightInput(
  firstName: _firstName(player),
  ageBand: ageBandLabel(player['birth_date'] as String?, now),
  position: player['player_position'] as String?,
  points: _int(stats['points']),
  fgAttempt: _int(stats['fg_attempt']),
  ftAttempt: _int(stats['ft_attempt']),
  assist: _int(stats['assist']),
  turnover: _int(stats['turnover']),
  steal: _int(stats['steal']),
  block: _int(stats['block']),
  offReb: _int(stats['off_reb']),
  defReb: _int(stats['def_reb']),
);

/// The story's facts from the latest `player_trend_snapshots` row.
PlayerInsightInput playerInsightInputFromRows({
  required Map<String, Object?> player,
  required Map<String, Object?> snapshot,
  required int totalGames,
  required DateTime now,
}) => PlayerInsightInput(
  firstName: _firstName(player),
  ageBand: ageBandLabel(player['birth_date'] as String?, now),
  position: player['player_position'] as String?,
  totalGames: totalGames,
  rollingPpsa: _double(snapshot['rolling_ppsa']),
  rollingAstTovRatio: _double(snapshot['rolling_ast_tov_ratio']),
  rollingAssistsPerGame: _double(snapshot['rolling_assists_per_game']),
  rollingDisruptScore: _double(snapshot['rolling_disrupt_score']),
  rollingPointsPerGame: _double(snapshot['rolling_points_per_game']),
  ppsaGamesAboveSolid: (snapshot['ppsa_games_above_solid'] as num?)?.toInt(),
  ppsaGamesAboveGood: (snapshot['ppsa_games_above_good'] as num?)?.toInt(),
  ppsaGamesAboveElite: (snapshot['ppsa_games_above_elite'] as num?)?.toInt(),
  trendDirectionPpsa: snapshot['trend_direction_ppsa'] as String?,
);

/// The story placeholder the Edge Function returns under [kStoryMinGames]
/// games. Not stored, as on the server.
Map<String, Object?> storyBelowThresholdInsight({
  required String? ageBand,
  required int gamesLogged,
  required DateTime now,
  required String promptVersion,
}) => {
  'version': 2,
  'model': null,
  'headline': null,
  'whats_working': null,
  'needs_development': null,
  'trend_direction': null,
  'strength_focus': null,
  'growth_edge': null,
  'prompt_version': promptVersion,
  'generated_at': now.toUtc().toIso8601String(),
  'age_band': ageBand,
  'games_included_count': gamesLogged,
  'below_threshold': true,
};
