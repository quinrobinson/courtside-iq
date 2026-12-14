// Prompts and response handling for the two AI insights, ported from the
// Edge Functions so an on-device model can run them (local-first plan, LF4).
//
// Source of truth until the Edge Functions retire:
//   supabase/functions/generate-game-insight/index.ts   (PROMPT_VERSION v3)
//   supabase/functions/generate-player-insight/index.ts (PROMPT_VERSION v3)
// test/insight_prompts_test.dart holds both ports to prompts produced by
// running that TypeScript (scripts/bakeoff/prompt_goldens.ts). Change the
// TypeScript, re-run that script, and the test tells you what to update here.
//
// The em dashes inside these prompts are part of the prompt text the model
// reads, copied as-is. They never reach a parent: every response goes through
// the dash strip below.
//
// Pure Dart: no Flutter, no Supabase.

import 'dart:convert';

import 'game_metrics.dart';
import 'game_row_meaning.dart' show cleanSummary;
import 'metrics_config.dart';

/// Matches SUMMARY_TARGET_CHARS in supabase/functions/_shared/insight_summary.ts.
const int kSummaryTargetChars = 50;

/// Below this many logged games there is no player-level story
/// (MIN_GAMES in generate-player-insight).
const int kPlayerInsightMinGames = 5;

// ---------------------------------------------------------------------------
// Per-game insight
// ---------------------------------------------------------------------------

const String kGameInsightSystemPrompt =
    '''You are a youth basketball development specialist writing a short insight for a parent about their child's game. Your voice is warm, encouraging, and grounded. You help parents see how numbers connect to their player's growth.

This insight is about THIS ONE GAME only. Do not summarize the player's development across games, judge their overall strengths and weaknesses, or produce a "what's working / what to work on / what to watch for" verdict. That cross-game development story is shown elsewhere in the app.

Guidelines:
- 2 to 3 sentences
- Use the player's first name naturally
- Reference specific tier language (Solid, Good, Elite) only when provided
- Never list raw stats; always connect them to development
- Never use em dashes ("—"). Use commas, periods, or parentheses instead. This is strict.
- Close with one small, encouraging observation about this game. You may add one small thing to try next time, but only if it is tied to something that happened in this game.
- summary is a separate headline for a list of games, not a shortened insight. At most $kSummaryTargetChars characters. Do NOT use the player's name and do not start with a pronoun (He, She, They, You). Sentence case, no closing period. Say what stood out in THIS game so it reads differently from other games, for example "Scoring efficiency was really impressive this game" or "Made efficient use of her chances with 18 points".
- highlight_metric MUST be one of "ppsa", "ast_tov", "disrupt", "effort" whenever any tier (Solid/Good/Elite) is provided for that metric. Only return null if no tier data is given.
- Output valid JSON only''';

/// What the per-game insight needs about one player's game.
class GameInsightInput {
  const GameInsightInput({
    required this.firstName,
    required this.ageBand,
    required this.position,
    required this.points,
    required this.fgAttempt,
    required this.ftAttempt,
    required this.assist,
    required this.turnover,
    required this.steal,
    required this.block,
    required this.offReb,
    required this.defReb,
  });

  final String firstName;

  /// '8U-10U' | '11U-13U' | '14U-18U', or null when there is no birth date.
  final String? ageBand;
  final String? position;
  final int points;
  final int fgAttempt;
  final int ftAttempt;
  final int assist;
  final int turnover;
  final int steal;
  final int block;
  final int offReb;
  final int defReb;

  int get shotAttempts => fgAttempt + ftAttempt;

  double get ppsaValue =>
      ppsa(fgAttempted: fgAttempt, ftAttempted: ftAttempt, points: points);

  GameTier? get ppsaTierValue =>
      ppsaTier(ppsaValue, ageBandFromString(ageBand));

  double? get astTovValue => astTovRatio(assists: assist, turnovers: turnover);

  GameTier? get astTovTierValue =>
      astTovTier(assists: assist, turnovers: turnover);

  int get disrupt =>
      disruptScore(steals: steal, blocks: block, oreb: offReb, dreb: defReb);

  GameTier? get disruptTierValue => disruptTier(disrupt);

  /// Under the shot minimum the Edge Function skips the model entirely and
  /// stores a below-threshold placeholder. The on-device path must do the same.
  bool get belowThreshold => shotAttempts < kPpsaMinAttempts;
}

String buildGameInsightUserPrompt(GameInsightInput g) {
  final astTov = g.astTovValue;
  final astTovLine = astTov == null
      ? 'Playmaking (AST/TOV): not yet rated (need at least 3 assists)'
      : 'Playmaking (AST/TOV): ${astTov.toStringAsFixed(2)} with ${g.assist} '
            'assists — ${g.astTovTierValue?.label ?? 'not yet rated'}';
  final bandSuffix = g.ageBand != null
      ? ' for ${g.ageBand}'
      : ' (age unknown, so no age-relative tier)';
  return '''Generate a game insight for ${g.firstName}'s recent game.

Age band: ${g.ageBand ?? 'unknown (no birth date on file)'}
Position: ${g.position ?? 'unknown'}

Game stats:
- Points: ${g.points}
- Scoring efficiency (PPSA): ${g.ppsaValue.toStringAsFixed(2)} — ${g.ppsaTierValue?.label ?? 'not yet rated'}$bandSuffix
- $astTovLine
- Effort + Disruption: ${g.disrupt} — ${g.disruptTierValue?.label ?? 'not yet rated'}

Return JSON with this exact shape:
{
  "text": "The insight, 2 to 3 sentences",
  "summary": "One-line headline, at most $kSummaryTargetChars characters, no name",
  "highlight_metric": "ppsa" | "ast_tov" | "disrupt" | "effort" | null,
  "tier_context": "Solid" | "Good" | "Elite" | null
}''';
}

const _tierRank = {GameTier.elite: 3, GameTier.good: 2, GameTier.solid: 1};

/// The Edge Function's fallback when the model omits highlight_metric:
/// strongest tier wins, ties break ppsa > disrupt > ast_tov.
String? pickHighlightMetric({
  GameTier? ppsa,
  GameTier? disrupt,
  GameTier? astTov,
}) {
  String? bestKey;
  var bestRank = 0;
  for (final (key, tier) in [
    ('ppsa', ppsa),
    ('disrupt', disrupt),
    ('ast_tov', astTov),
  ]) {
    final rank = tier == null ? 0 : _tierRank[tier]!;
    if (rank > bestRank) {
      bestKey = key;
      bestRank = rank;
    }
  }
  return bestKey;
}

class GameInsightResult {
  const GameInsightResult({
    required this.text,
    required this.summary,
    required this.highlightMetric,
    required this.tierContext,
  });

  final String text;

  /// Null when missing, over the length limit or unusable. The app then
  /// derives the row line itself, exactly as it does for Claude today.
  final String? summary;
  final String? highlightMetric;
  final String? tierContext;

  Map<String, Object?> toJson() => {
    'text': text,
    'summary': summary,
    'highlight_metric': highlightMetric,
    'tier_context': tierContext,
  };
}

/// Turns a model's raw reply into the stored shape, applying every clean-up
/// the Edge Function applies. Throws [FormatException] when the reply is not
/// the JSON object asked for, or has no usable text.
GameInsightResult parseGameInsightResponse(String raw, GameInsightInput g) {
  final parsed = _decodeObject(raw);
  final text = _stripDashes(parsed['text']);
  if (text.trim().isEmpty) {
    throw const FormatException('reply has no text');
  }
  return GameInsightResult(
    text: text,
    summary: cleanSummary(
      _stringOrNull(parsed['summary']),
      firstName: g.firstName,
    ),
    highlightMetric:
        _nullIfNone(parsed['highlight_metric']) ??
        pickHighlightMetric(
          ppsa: g.ppsaTierValue,
          disrupt: g.disruptTierValue,
          astTov: g.astTovTierValue,
        ),
    tierContext: _nullIfNone(parsed['tier_context']),
  );
}

// ---------------------------------------------------------------------------
// Player development story (5-game window)
// ---------------------------------------------------------------------------

const String kPlayerInsightSystemPrompt =
    '''You are a youth basketball development specialist writing a short development story for a parent about their child's growth across their last 5 games. Your voice is warm, encouraging, and grounded. You connect rolling trends to development, not raw stats.

The story has three distinct sections. Each stands on its own and must not restate the others.

Section 1 — "whats_working" (BRIGHT SPOTS):
- 1 to 2 sentences, max 40 words
- Identify one clear strength anchored to a rolling trend signal (improving PPSA, consistent Solid+ efficiency, steady playmaking, disruptive defense across the window, etc.), not a single good game
- Reference tier language (Solid, Good, Elite) only when it strengthens the point
- Use the player's first name at least once
- Must be specific. Do not generalize ("is doing well")

Section 2 — "needs_development" (ROOM TO GROW):
- 1 to 2 sentences, max 40 words
- Name one real gap or volatile area visible in the rolling metrics
- Frame positively as a developmental opportunity, never deficit-coded. "Still building", "the next layer", "coming together" are the register. Banned: "weak", "poor", "struggling", "bad at"
- Must connect to an underlying skill or decision, not a stat to chase

Section 3 — "growth_edge" (WATCH FOR NEXT):
- One concrete in-game moment plus the micro-decision to watch for (e.g. "when the ball gets swung to the weak-side wing", "after a defensive rebound in transition")
- Tied to the same growth area as "needs_development" but NOT a restatement of it; this is the observable moment, not the theme
- Describes a read or micro-decision, not a volume goal ("shoot more threes" is banned)
- Max 22 words. Encouraging, not prescriptive

Global rules:
- Tier hierarchy is Solid then Good then Elite. Solid is the entry level, not weak.
- Reference trend direction (improving, stable, declining) honestly but gently
- Never list raw stat lines; always connect patterns to growth
- Never use em dashes ("—"). Use commas, periods, or parentheses instead. This is strict.
- Output valid JSON only''';

/// The rolling-window numbers the story is written from: one
/// player_trend_snapshots row.
class PlayerInsightInput {
  const PlayerInsightInput({
    required this.firstName,
    required this.ageBand,
    required this.position,
    required this.totalGames,
    this.rollingPpsa,
    this.rollingAstTovRatio,
    this.rollingAssistsPerGame,
    this.rollingDisruptScore,
    this.rollingPointsPerGame,
    this.ppsaGamesAboveSolid,
    this.ppsaGamesAboveGood,
    this.ppsaGamesAboveElite,
    this.trendDirectionPpsa,
  });

  final String firstName;
  final String? ageBand;
  final String? position;
  final int totalGames;
  final double? rollingPpsa;
  final double? rollingAstTovRatio;
  final double? rollingAssistsPerGame;
  final double? rollingDisruptScore;
  final double? rollingPointsPerGame;
  final int? ppsaGamesAboveSolid;
  final int? ppsaGamesAboveGood;
  final int? ppsaGamesAboveElite;
  final String? trendDirectionPpsa;

  bool get belowThreshold => totalGames < kPlayerInsightMinGames;
}

String _fixed(double? v, int digits) =>
    v == null ? 'n/a' : v.toStringAsFixed(digits);

String buildPlayerInsightUserPrompt(PlayerInsightInput p) =>
    '''Generate a 5-game development story for ${p.firstName}.

Age band: ${p.ageBand ?? 'unknown (no birth date on file)'}
Position: ${p.position ?? 'unknown'}
Games logged overall: ${p.totalGames}

Rolling 5-game metrics:
- Points per game: ${_fixed(p.rollingPointsPerGame, 1)}
- Scoring efficiency (PPSA): ${_fixed(p.rollingPpsa, 2)}
- Games above Solid PPSA: ${p.ppsaGamesAboveSolid ?? 0} of 5
- Games above Good PPSA: ${p.ppsaGamesAboveGood ?? 0} of 5
- Games above Elite PPSA: ${p.ppsaGamesAboveElite ?? 0} of 5
- Playmaking (AST/TOV): ${_fixed(p.rollingAstTovRatio, 2)}
- Assists per game: ${_fixed(p.rollingAssistsPerGame, 1)}
- Effort + Disruption (avg): ${_fixed(p.rollingDisruptScore, 1)}
- PPSA trend vs prior snapshot: ${p.trendDirectionPpsa ?? 'stable'}

Return JSON with this exact shape:
{
  "headline": "2 to 6 word title",
  "whats_working": "1 to 2 sentences on the clearest strength, anchored to a trend. Max 40 words.",
  "needs_development": "1 to 2 sentences on one real growth area, framed positively. Max 40 words.",
  "trend_direction": "improving" | "stable" | "declining",
  "strength_focus": "scoring" | "playmaking" | "disruption" | "consistency",
  "growth_edge": "One concrete in-game moment + the read to watch for. Anchored to the same area as needs_development. Max 22 words."
}''';

class PlayerInsightResult {
  const PlayerInsightResult({
    required this.headline,
    required this.whatsWorking,
    required this.needsDevelopment,
    required this.trendDirection,
    required this.strengthFocus,
    required this.growthEdge,
  });

  final String headline;
  final String whatsWorking;
  final String needsDevelopment;
  final String? trendDirection;
  final String? strengthFocus;
  final String? growthEdge;

  Map<String, Object?> toJson() => {
    'headline': headline,
    'whats_working': whatsWorking,
    'needs_development': needsDevelopment,
    'trend_direction': trendDirection,
    'strength_focus': strengthFocus,
    'growth_edge': growthEdge,
  };
}

/// Same clean-up as generate-player-insight. Throws [FormatException] when
/// the reply is not the JSON object asked for.
PlayerInsightResult parsePlayerInsightResponse(String raw) {
  final parsed = _decodeObject(raw);
  final edge = parsed['growth_edge'];
  return PlayerInsightResult(
    headline: _stripDashes(parsed['headline']),
    whatsWorking: _stripDashes(parsed['whats_working']),
    needsDevelopment: _stripDashes(parsed['needs_development']),
    trendDirection: _nullIfNone(parsed['trend_direction']),
    strengthFocus: _nullIfNone(parsed['strength_focus']),
    growthEdge: (edge == null || edge == '' || edge == false)
        ? null
        : _stripDashes(edge),
  );
}

// ---------------------------------------------------------------------------
// Shared clean-up
// ---------------------------------------------------------------------------

final _openFence = RegExp(r'^```(?:json)?\s*', caseSensitive: false);
final _closeFence = RegExp(r'\s*```$', caseSensitive: false);
final _dash = RegExp(r'\s*—\s*');

/// Parses a model reply into a JSON object: strips ``` fences first.
/// Throws [FormatException] when it is not one.
Map<String, Object?> decodeInsightReply(String raw) => _decodeObject(raw);

/// JS `String(v ?? "")` then the em dash strip, as the Edge Functions do.
String stripEmDashes(Object? v) => _stripDashes(v);

Map<String, Object?> _decodeObject(String raw) {
  final cleaned = raw
      .trim()
      .replaceFirst(_openFence, '')
      .replaceFirst(_closeFence, '')
      .trim();
  final Object? decoded;
  try {
    decoded = jsonDecode(cleaned);
  } on FormatException {
    rethrow;
  }
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('reply is not a JSON object');
  }
  return decoded;
}

/// JS `String(v ?? "")` then the em dash strip.
String _stripDashes(Object? v) =>
    (v == null ? '' : '$v').replaceAll(_dash, ', ');

String? _stringOrNull(Object? v) => v is String ? v : null;

/// JSON null, and the "none" sentinel a guided-generation enum uses for
/// "no value", both mean null.
String? _nullIfNone(Object? v) {
  if (v == null) return null;
  final s = '$v';
  return s == 'none' || s.isEmpty ? null : s;
}
