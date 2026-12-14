// On-device insight prompts, version "v4-od" (local-first plan, LF5).
//
// The first iPhone run (2026-12-14) used Claude's v3 prompts unchanged. Apple's
// model wrote warmly and fast but got facts wrong: the wrong tier in 2 of 20
// games, a trend described as "improving" when it was declining, movement and
// court locations a box score cannot know, and the same opener and closer over
// and over. It also guessed pronouns (so does Claude: the app stores no gender).
//
// So here the CODE decides every fact and every stored label, and the model
// only writes sentences:
//   - tier per metric, the highlight metric, trend direction and strength
//     focus are computed and handed over as facts, never generated;
//   - the stored labels (highlight_metric, tier_context, trend_direction,
//     strength_focus) come from code, not from the reply;
//   - the model is told it only has a box score, to use the first name and no
//     pronouns, and to mention a real number;
//   - the closing angle rotates, chosen in code, so notes stop sounding alike.
//
// The replies come back in the same stored shape as v3 (GameInsightResult,
// PlayerInsightResult), so nothing downstream changes.
//
// Pure Dart: no Flutter, no Supabase.

import 'game_metrics.dart';
import 'game_row_meaning.dart' show cleanSummary;
import 'insight_prompts.dart';
import 'metrics_config.dart';

const String kOnDevicePromptVersion = 'v4-od';

// ---------------------------------------------------------------------------
// Per-game note
// ---------------------------------------------------------------------------

const String kGameInsightOdSystemPrompt =
    '''You write a short note to a parent about their child's basketball game. Your voice is warm, specific and encouraging, like a good youth coach.

Rules:
- You only have the box score facts you are given. You do NOT know how the player moved, where on the court anything happened, or when in the game it happened. Never describe movement, court locations, game moments, focus or attitude.
- Use the player's first name. Never use he, she, him, her, his, hers, they or them for the player. Repeat the name or rephrase instead.
- Use the levels exactly as given (Solid, Good, Elite). Solid is the first level and is a good thing. Never upgrade or downgrade a level.
- Mention at least one number from the facts, in plain words.
- Never use em dashes.''';

/// What to close the note with. Chosen in code so a season of notes varies.
const List<String> _gameClosings = [
  'End with one encouraging sentence about what this game shows about the player\'s development.',
  'End with one small, concrete thing to look for in the next game, tied to the highlighted area.',
  'End with one sentence the parent could say to the player on the ride home.',
  'End with one sentence on how this area of the game tends to grow with practice and games.',
];

String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

String _metricName(String key) => switch (key) {
  'ppsa' => 'Scoring efficiency',
  'ast_tov' => 'Playmaking (assists against turnovers)',
  'disrupt' => 'Effort + Disruption (steals, blocks, rebounds)',
  _ => key,
};

/// The closing angle for one game: stable for the same game, varied across
/// games. [seed] is anything that differs per game (the game id in the app).
String gameClosingFor(String seed) {
  var h = 0;
  for (final c in seed.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _gameClosings[h % _gameClosings.length];
}

String buildGameInsightOdPrompt(GameInsightInput g, {required String seed}) {
  final highlight = pickHighlightMetric(
    ppsa: g.ppsaTierValue,
    disrupt: g.disruptTierValue,
    astTov: g.astTovTierValue,
  );
  final band = g.ageBand;
  final ppsaLine = g.ppsaTierValue == null
      ? 'Scoring efficiency: ${g.ppsaValue.toStringAsFixed(2)} points per shot attempt, no level reached${band == null ? ' (age unknown, so no level)' : ''}'
      : 'Scoring efficiency: ${g.ppsaValue.toStringAsFixed(2)} points per shot attempt, ${g.ppsaTierValue!.label} level for $band';
  final astLine = g.astTovValue == null
      ? 'Playmaking: ${_count(g.assist, 'assist', 'assists')} and ${_count(g.turnover, 'turnover', 'turnovers')}, not rated (needs at least 3 assists)'
      : 'Playmaking: ${_count(g.assist, 'assist', 'assists')} and ${_count(g.turnover, 'turnover', 'turnovers')}, ${g.astTovTierValue!.label} level';
  final disruptLine = g.disruptTierValue == null
      ? 'Effort + Disruption: ${_count(g.steal, 'steal', 'steals')}, ${_count(g.block, 'block', 'blocks')}, ${_count(g.offReb + g.defReb, 'rebound', 'rebounds')}, no level reached'
      : 'Effort + Disruption: ${_count(g.steal, 'steal', 'steals')}, ${_count(g.block, 'block', 'blocks')}, ${_count(g.offReb + g.defReb, 'rebound', 'rebounds')}, ${g.disruptTierValue!.label} level';
  final highlightLine = highlight == null
      ? 'Highlight: none of the three areas reached a level this game. Keep it kind and forward-looking; do not dwell on what went wrong.'
      : 'Highlight: ${_metricName(highlight)} at the ${_tierOf(g, highlight)!.label} level. Lead with this.';

  return '''Facts:
- Player: ${g.firstName}${g.position == null ? '' : ', ${g.position}'}${band == null ? '' : ', $band'}
- Points: ${g.points}
- $ppsaLine
- $astLine
- $disruptLine
- $highlightLine

Write:
- text: 2 to 3 sentences for the parent. ${gameClosingFor(seed)}
- summary: a headline for a list of games, at most 40 characters, no name, no pronoun, sentence case, no period. Say what stood out. Never negative.

Return JSON: {"text": "...", "summary": "..."}''';
}

GameTier? _tierOf(GameInsightInput g, String metric) => switch (metric) {
  'ppsa' => g.ppsaTierValue,
  'ast_tov' => g.astTovTierValue,
  'disrupt' => g.disruptTierValue,
  _ => null,
};

/// Reply -> stored shape. The model's own labels, if any, are ignored.
GameInsightResult parseGameInsightOdResponse(String raw, GameInsightInput g) {
  final parsed = decodeInsightReply(raw);
  final text = stripEmDashes(parsed['text']);
  if (text.trim().isEmpty) {
    throw const FormatException('reply has no text');
  }
  final highlight = pickHighlightMetric(
    ppsa: g.ppsaTierValue,
    disrupt: g.disruptTierValue,
    astTov: g.astTovTierValue,
  );
  final summary = parsed['summary'];
  return GameInsightResult(
    text: text,
    summary: cleanSummary(
      summary is String ? summary : null,
      firstName: g.firstName,
    ),
    highlightMetric: highlight,
    tierContext: highlight == null ? null : _tierOf(g, highlight)!.label,
  );
}

// ---------------------------------------------------------------------------
// Player story (last 5 games)
// ---------------------------------------------------------------------------

const String kPlayerInsightOdSystemPrompt =
    '''You write a short development story for a parent about their child's last 5 basketball games. Your voice is warm, honest and encouraging, like a good youth coach.

Rules:
- Use only the facts you are given. Never contradict them. If the trend is declining or stable, never say improving, rising, climbing or growing.
- Use the player's first name. Never use he, she, him, her, his, hers, they or them for the player.
- Levels are Solid, then Good, then Elite. Solid is the first level and is a good thing. Use the levels exactly as given.
- Frame growth areas as the next layer, never as a weakness. Never use: weak, poor, struggling, bad at.
- Never use em dashes.''';

/// What the story is mainly about. Decided in code so it always matches the
/// numbers (the model tagged one story "disruption" while writing about
/// playmaking).
String strengthFocusFor(PlayerInsightInput p) {
  final good = p.ppsaGamesAboveGood ?? 0;
  final astTov = p.rollingAstTovRatio ?? 0;
  final disrupt = p.rollingDisruptScore ?? 0;
  if (good >= 3) return 'scoring';
  if (astTov >= 2 && (p.rollingAssistsPerGame ?? 0) >= 1) return 'playmaking';
  if (disrupt >= kDisruptGoodMin) return 'disruption';
  return 'consistency';
}

/// The one area to grow, also decided in code, and never the strength itself.
String growthAreaFor(PlayerInsightInput p, String strength) {
  final good = p.ppsaGamesAboveGood ?? 0;
  final astTov = p.rollingAstTovRatio;
  if (strength != 'playmaking' && (astTov == null || astTov < 2)) {
    return 'playmaking: reading when to pass and when to attack';
  }
  if (strength != 'scoring' && good < 3) {
    return 'scoring efficiency: shot selection, choosing good shots';
  }
  return 'effort and disruption: steals, blocks and rebounds';
}

String _trendWords(String? t) => switch (t) {
  'improving' => 'improving (better than the previous 5-game window)',
  'declining' =>
    'declining (a little below the previous 5-game window). Say so gently and honestly. Do not say improving.',
  _ =>
    'stable (about the same as the previous 5-game window). Do not say improving or declining.',
};

String buildPlayerInsightOdPrompt(PlayerInsightInput p) {
  final strength = strengthFocusFor(p);
  String f(double? v, int d) =>
      v == null ? 'not available' : v.toStringAsFixed(d);
  return '''Facts about ${p.firstName}'s last 5 games:
- Player: ${p.firstName}${p.position == null ? '' : ', ${p.position}'}${p.ageBand == null ? '' : ', ${p.ageBand}'}, ${p.totalGames} games logged in all
- Points per game: ${f(p.rollingPointsPerGame, 1)}
- Scoring efficiency: at Solid level or better in ${p.ppsaGamesAboveSolid ?? 0} of 5 games, Good or better in ${p.ppsaGamesAboveGood ?? 0} of 5, Elite in ${p.ppsaGamesAboveElite ?? 0} of 5
- Scoring efficiency trend: ${_trendWords(p.trendDirectionPpsa)}
- Playmaking: ${f(p.rollingAssistsPerGame, 1)} assists per game, ${f(p.rollingAstTovRatio, 2)} assists per turnover
- Effort + Disruption average: ${f(p.rollingDisruptScore, 1)}
- Main strength to write about: $strength
- Area to grow: ${growthAreaFor(p, strength)}

Write:
- headline: 2 to 5 words naming the strength. Do not use rise, climb or steady.
- whats_working: 1 to 2 sentences, at most 35 words, on the main strength, using one of the numbers above. Use the first name.
- needs_development: 1 to 2 sentences, at most 35 words, on the area to grow, framed as the next layer.
- growth_edge: one sentence, at most 18 words, naming one in-game moment a parent can watch for that tests the area to grow.

Return JSON: {"headline": "...", "whats_working": "...", "needs_development": "...", "growth_edge": "..."}''';
}

/// Reply -> stored shape. trend_direction and strength_focus come from code.
PlayerInsightResult parsePlayerInsightOdResponse(
  String raw,
  PlayerInsightInput p,
) {
  final parsed = decodeInsightReply(raw);
  final edge = parsed['growth_edge'];
  final working = stripEmDashes(parsed['whats_working']);
  if (working.trim().isEmpty) {
    throw const FormatException('reply has no whats_working');
  }
  return PlayerInsightResult(
    headline: stripEmDashes(parsed['headline']),
    whatsWorking: working,
    needsDevelopment: stripEmDashes(parsed['needs_development']),
    trendDirection: p.trendDirectionPpsa ?? 'stable',
    strengthFocus: strengthFocusFor(p),
    growthEdge: (edge == null || edge == '') ? null : stripEmDashes(edge),
  );
}
