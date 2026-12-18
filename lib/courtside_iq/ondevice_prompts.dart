// On-device insight prompts (local-first plan, LF5). Current: "v7-od".
//
// How we got here, on Apple's on-device model with the same 25 cases:
//   v3 (Claude's live prompts): warm, but the wrong tier in 2 of 20 games, a
//     declining trend called "improving", invented movement and court
//     locations, the same opener and closer again and again, guessed pronouns.
//   v4-od (code supplies the facts): every fact and label right, no pronouns,
//     no contradictions, but it read like a stat sheet ("achieved scoring
//     efficiency at the Elite level with 1.61 points per shot attempt"). It got
//     the efficiency number wrong whenever it turned it into words (4 of 20),
//     quoted lines at the child, and wrote "no level was reached in any area"
//     for a quiet game.
//   v5-od: the efficiency decimal is never shown to the model; facts in plain
//     words; a worked example sets the voice; a quiet game is framed around
//     something real. Scored 8/20 games and 3/5 stories shippable. Still said
//     untrue things in 3 games ("without scoring" on 17 points, effort with 0
//     steals/blocks/rebounds, rebounds "rated Elite"), guessed pronouns, and
//     leaned on stock phrases ("worth celebrating" 5 times).
//   v6-od: every reply is checked against the facts in code
//     (ondevice_reply_check.dart) and retried once with the problems listed;
//     stock phrases banned; the "worth celebrating" closing replaced; points
//     stated apart from the efficiency level; the quiet-game positive picked in
//     code; the growth area is never a strength the player already has.
//     iPhone: no wrong fact or guessed pronoun got through; 9/20 games and 4/5
//     stories shippable; 8 template fallbacks, 4 of them stories refused only
//     for a 2-word headline the model would not lengthen; "focus on" refused
//     4 times needlessly; one note ended in a stray comma.
//   v7-od (this file): code writes the story headline; "focus" is allowed;
//     stray punctuation after the last sentence is dropped in code and stray
//     punctuation inside the text is refused.
//
// Unchanged from v4-od: the CODE decides every fact and every stored label
// (highlight_metric, tier_context, trend_direction, strength_focus, and from
// v7-od the story headline); the model
// only writes sentences; first name, never pronouns (the app stores no gender).
// Replies come back in the v3 stored shapes, so nothing downstream changes.
//
// Pure Dart: no Flutter, no Supabase.

import 'game_metrics.dart';
import 'game_row_meaning.dart' show cleanSummary;
import 'insight_prompts.dart';
import 'metrics_config.dart';

const String kOnDevicePromptVersion = 'v10-od';

String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

// ---------------------------------------------------------------------------
// Per-game note
// ---------------------------------------------------------------------------

const String kGameInsightOdSystemPrompt =
    '''You write a short note to a parent about their child's basketball game, in the voice of a warm, encouraging youth coach who explains what the numbers mean for the child's growth.

Rules:
- You only have the box score facts you are given. You do NOT know how the player moved, where on the court anything happened, or when in the game it happened. Never describe movement, court locations, game moments, focus or attitude.
- Do not just list the facts. Say what the highlight means for the player's development, in plain words a parent understands.
- Use the player's first name. Never use he, she, him, her, his, hers, they, them or their for the player. For the numbers, write those or these, not they.
- Write to the parent. Never address the child, never use quotation marks.
- Use the levels exactly as given (Solid, Good, Elite). Solid is the first level and is a good thing. A level belongs to a whole area (scoring, playmaking, or defense and hustle), never to one count like rebounds or steals. Never write "solid" in lowercase.
- Name areas in plain words a parent uses: scoring, setting up teammates, defense and hustle. Never use app labels or abbreviations such as disruption, PPSA or AST/TOV.
- Stay on the highlight: write only about the area in the Highlight line, plus the points. Never mention any other area or its counts.
- The game is over. Never write as if it is still going on.
- Only state what the facts say. Never say a player did not score if Points is above 0. Never describe effort or defense if steals, blocks and rebounds are all 0.
- Mention at least one count from the facts (points, assists, steals, rebounds or blocks), with the exact number.
- Plain, specific words. Never use: worth celebrating, shines, incredible, remarkable, exceptional, outstanding, proving.
- Exactly 2 or 3 sentences. Never use em dashes.

Example facts:
- Player: Jamie, Forward, 11U-13U
- Points: 9 scored. Scoring: made good use of shot attempts: Good level
- Defense and hustle: 3 steals, 1 block, 8 rebounds: Elite level
- Highlight: Defense and hustle, Elite level
Example note:
Jamie was everywhere on the glass with 8 rebounds, and with 3 steals and a block on top, that is Elite level defense and hustle. That kind of work does not depend on shots falling, which makes it one of the most reliable parts of Jamie's game. Next game, see whether those rebounds start turning into quick outlet passes.''';

/// What to close the note with. Chosen in code so a season of notes varies.
const List<String> _gameClosings = [
  'End with one small, concrete thing to look for next game, tied to the highlight.',
  'End with what this game shows about where the player is growing.',
  'End with what one number from the facts means for the next step in the player\'s development.',
];

/// A quieter game always closes on growth, never on something to watch for:
/// with no highlight to tie it to, v8-od invented movement ("watch how Riley
/// moves to the front of the court early to get open").
const String _quietClosing =
    'End with what this game shows about where the player is growing.';

/// For a game with no highlight: the one real positive the note is built
/// around, picked in code. v5-od left the choice to the model, which
/// described effort and disruption for a game with 0 steals, blocks and
/// rebounds.
String quietGamePositive(GameInsightInput g) {
  final rebounds = g.offReb + g.defReb;
  if (g.points > 0) return '${_count(g.points, 'point', 'points')} scored';
  if (g.assist > 0) {
    return '${_count(g.assist, 'assist', 'assists')}, setting up teammates';
  }
  if (rebounds > 0) return _count(rebounds, 'rebound', 'rebounds');
  if (g.steal + g.block > 0) {
    return '${_count(g.steal, 'steal', 'steals')} and ${_count(g.block, 'block', 'blocks')}';
  }
  final shots = g.fgAttempt + g.ftAttempt;
  if (shots > 0) {
    return '${_count(shots, 'shot attempt', 'shot attempts')}: kept looking for a shot';
  }
  return 'played the game; keep the note short and encouraging';
}

/// Area names as the model sees them: plain words, never the app's labels.
/// v7-od copied "Effort + Disruption" into a note ("1 rebound in effort plus
/// disruption"), which reads as jargon to a parent.
String _metricName(String key) => switch (key) {
  'ppsa' => 'Scoring',
  'ast_tov' => 'Playmaking',
  'disrupt' => 'Defense and hustle',
  _ => key,
};

int _hash(String seed) {
  var h = 0;
  for (final c in seed.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// The closing angle for one game: stable for the same game, varied across
/// games. [seed] is anything that differs per game (the game id in the app).
String gameClosingFor(String seed) =>
    _gameClosings[_hash(seed) % _gameClosings.length];

/// The one-line summary for the games list, written in code from the
/// highlight (v8-od). v7-od left it to the model, which led a 13-point game
/// at a Good scoring level with "1 rebound and effort". Null for a game with
/// no highlight: the app then derives the row line itself, as it does today
/// when a summary is missing.
String? gameSummaryFor(GameInsightInput g, {required String seed}) {
  final highlight = pickHighlightMetric(
    ppsa: g.ppsaTierValue,
    disrupt: g.disruptTierValue,
    astTov: g.astTovTierValue,
  );
  if (highlight == null) return null;
  final level = _tierOf(g, highlight)!.label;
  final rebounds = g.offReb + g.defReb;
  final options = switch (highlight) {
    'ppsa' => [
      if (g.points > 0) '${_count(g.points, 'point', 'points')} on smart shots',
      'Making shot chances count',
      '$level level scoring',
    ],
    'ast_tov' => [
      'Setting teammates up to score',
      if (g.assist > 0)
        '${_count(g.assist, 'assist', 'assists')} for teammates',
      '$level level playmaking',
    ],
    _ => [
      'Hustle all over the floor',
      if (rebounds > 0)
        '${_count(rebounds, 'rebound', 'rebounds')} and real hustle',
      '$level level defense and hustle',
    ],
  };
  return cleanSummary(
    options[_hash('$seed/summary') % options.length],
    firstName: g.firstName,
  );
}

GameTier? _tierOf(GameInsightInput g, String metric) => switch (metric) {
  'ppsa' => g.ppsaTierValue,
  'ast_tov' => g.astTovTierValue,
  'disrupt' => g.disruptTierValue,
  _ => null,
};

String buildGameInsightOdPrompt(GameInsightInput g, {required String seed}) {
  final highlight = pickHighlightMetric(
    ppsa: g.ppsaTierValue,
    disrupt: g.disruptTierValue,
    astTov: g.astTovTierValue,
  );
  final band = g.ageBand;
  final rebounds = g.offReb + g.defReb;

  // Scoring: the level in words, never the efficiency decimal (v4-od
  // mistranslated it in 4 of 20 games). The points are stated on their own so
  // "no level" is never read as "no scoring" (v5-od wrote "even without
  // scoring" for a 17-point game with no age on file).
  final scoring = g.ppsaTierValue != null
      ? 'made good use of shot attempts: ${g.ppsaTierValue!.label} level'
      : band == null
      ? 'no efficiency level, only because the age is not known'
      : 'efficiency not at a level yet';
  final playmaking = g.astTovTierValue == null
      ? '${_count(g.assist, 'assist', 'assists')} and ${_count(g.turnover, 'turnover', 'turnovers')}, not rated yet'
      : '${_count(g.assist, 'assist', 'assists')} and ${_count(g.turnover, 'turnover', 'turnovers')}: ${g.astTovTierValue!.label} level';
  final effortCounts =
      '${_count(g.steal, 'steal', 'steals')}, ${_count(g.block, 'block', 'blocks')}, ${_count(rebounds, 'rebound', 'rebounds')}';
  final effort = g.disruptTierValue == null
      ? '$effortCounts, not at a level yet'
      : '$effortCounts: ${g.disruptTierValue!.label} level';
  // With a highlight, an area that reached no level is left out (v7-od
  // padded a 13-point game with "1 rebound"). v9-od went further and showed
  // only the highlight, and the model filled the gap with invented movement
  // ("movement to open space", "fast transitions"): 5 of 20 shippable
  // against v8-od's 9. So v10-od keeps v8-od's facts; the reply check is
  // what stops a second area being dragged in.
  final showPlaymaking = highlight == null || g.astTovTierValue != null;
  final showEffort = highlight == null || g.disruptTierValue != null;

  final String highlightLine;
  if (highlight == null) {
    highlightLine =
        'Highlight: a quieter game. Build the note around this real positive: ${quietGamePositive(g)}. '
        'Never mention levels that were not reached or what did not happen.';
  } else {
    highlightLine =
        'Highlight: ${_metricName(highlight)}, ${_tierOf(g, highlight)!.label} level. Lead with this and stay on it.';
  }

  return '''Facts:
- Player: ${g.firstName}${g.position == null ? '' : ', ${g.position}'}${band == null ? '' : ', $band'}
- Points: ${g.points} scored. Scoring: $scoring
${showPlaymaking ? '- Playmaking: $playmaking\n' : ''}${showEffort ? '- Defense and hustle: $effort\n' : ''}- $highlightLine

Write text: 2 or 3 sentences to the parent. ${highlight == null ? _quietClosing : gameClosingFor(seed)}

Return JSON: {"text": "..."}''';
}

/// Drops stray punctuation left after the last sentence. v6-od ended one note
/// with "...consistency in scoring.  ," and the check let it through.
String trimTrailingJunk(String s) =>
    s.replaceFirst(RegExp(r'(?<=[.!?])[\s,;:]+$'), '').trimRight();

/// Reply -> stored shape. The summary line comes from code (v8-od), from the
/// same [seed] the prompt used; any summary or labels in the reply are ignored.
GameInsightResult parseGameInsightOdResponse(
  String raw,
  GameInsightInput g, {
  String seed = '',
}) {
  final parsed = decodeInsightReply(raw);
  final text = trimTrailingJunk(stripEmDashes(parsed['text']));
  if (text.trim().isEmpty) {
    throw const FormatException('reply has no text');
  }
  final highlight = pickHighlightMetric(
    ppsa: g.ppsaTierValue,
    disrupt: g.disruptTierValue,
    astTov: g.astTovTierValue,
  );
  return GameInsightResult(
    text: text,
    summary: gameSummaryFor(g, seed: seed),
    highlightMetric: highlight,
    tierContext: highlight == null ? null : _tierOf(g, highlight)!.label,
  );
}

// ---------------------------------------------------------------------------
// Player story (last 5 games)
// ---------------------------------------------------------------------------

const String kPlayerInsightOdSystemPrompt =
    '''You write a short development story for a parent about their child's last 5 basketball games, in the voice of a warm, honest youth coach.

Rules:
- Use only the facts you are given. Never contradict them. If the trend is declining or stable, never say improving, rising, climbing or growing.
- In whats_working and needs_development, describe patterns across games only. Never invent game situations (fast breaks, final minutes, specific plays).
- Use the player's first name. Never use he, she, him, her, his, hers, they or them for the player.
- Levels are Solid, then Good, then Elite. Solid is the first level and is a good thing.
- Name areas in plain words a parent uses: scoring, playmaking, defense and hustle. Never use app labels or abbreviations such as disruption, PPSA or AST/TOV, and never quote a raw score.
- Frame the growth area as the next layer, never as a weakness. Never use: weak, poor, struggling, bad at, needs to.
- Plain, specific words. Never use: worth celebrating, shines, incredible, remarkable, exceptional, outstanding, proving. Never write "solid" in lowercase.
- Never use em dashes. End every sentence with a period.

Example facts:
- Player: Jamie, Forward, 11U-13U
- Main strength: defense and hustle: steals, blocks and rebounds. Evidence: Good level defense and hustle across the last 5 games
- Scoring efficiency trend: stable. Mention it in one short, gentle clause.
- Area to grow: playmaking, reading when to pass and when to attack
Example story:
whats_working: Jamie's defense and hustle has stayed at a Good level across the last five games, and with scoring holding steady, that work is a dependable part of every game.
needs_development: The next layer is playmaking: reading when to keep attacking and when a teammate is in a better spot.
growth_edge: After Jamie grabs a rebound, watch whether the first look goes up the floor to a teammate.''';

/// What the story is mainly about. Decided in code so it always matches the
/// numbers (v3 tagged one story "disruption" while writing about playmaking).
String strengthFocusFor(PlayerInsightInput p) {
  final good = p.ppsaGamesAboveGood ?? 0;
  final astTov = p.rollingAstTovRatio ?? 0;
  final disrupt = p.rollingDisruptScore ?? 0;
  if (good >= 3) return 'scoring';
  if (astTov >= 2 && (p.rollingAssistsPerGame ?? 0) >= 1) return 'playmaking';
  if (disrupt >= kDisruptGoodMin) return 'disruption';
  return 'consistency';
}

/// The one number that proves the strength, written out so the model does not
/// have to pick (or misread) it.
String strengthEvidenceFor(PlayerInsightInput p, String strength) {
  String f(double? v, int d) => (v ?? 0).toStringAsFixed(d);
  return switch (strength) {
    'scoring' =>
      'Good or better scoring efficiency in ${p.ppsaGamesAboveGood ?? 0} of the last 5 games'
          '${(p.ppsaGamesAboveElite ?? 0) > 0 ? ', Elite in ${p.ppsaGamesAboveElite}' : ''}',
    'playmaking' =>
      '${f(p.rollingAstTovRatio, 1)} assists for every turnover across the last 5 games',
    'disruption' =>
      // No raw score: v9-od copied "Effort and disruption ... 10.5" into a
      // story, a label and a number that mean nothing to a parent.
      'Good level defense and hustle across the last 5 games',
    _ =>
      'Solid or better scoring efficiency in ${p.ppsaGamesAboveSolid ?? 0} of the last 5 games',
  };
}

String _strengthWords(String s) => switch (s) {
  'scoring' => 'scoring efficiency, making good use of shots',
  'playmaking' =>
    'playmaking, taking care of the ball while creating for others',
  'disruption' => 'defense and hustle: steals, blocks and rebounds',
  _ => 'consistency, showing up at a steady level game after game',
};

/// The one area to grow, also decided in code: never the strength itself, and
/// never an area already at Good. v5-od sent Riley (Effort + Disruption 12.1 a
/// game, Good) "effort and disruption" as the area to grow, because it was the
/// only area left.
String growthAreaFor(PlayerInsightInput p, String strength) {
  final good = p.ppsaGamesAboveGood ?? 0;
  final astTov = p.rollingAstTovRatio;
  if (strength != 'playmaking' && (astTov == null || astTov < 2)) {
    return 'playmaking: reading when to pass and when to attack';
  }
  if (strength != 'scoring' && good < 3) {
    return 'scoring efficiency: shot selection, choosing good shots';
  }
  if (strength != 'disruption' &&
      (p.rollingDisruptScore ?? 0) < kDisruptGoodMin) {
    return 'defense and hustle: steals, blocks and rebounds';
  }
  // Everything is already at a good level: the next layer is creating more,
  // not fixing anything.
  return 'playmaking: creating more chances for teammates each game';
}

/// Story headlines, written in code. v6-od asked the model for 3 to 6 words
/// and got 2 ("Scoring Pattern", "Playmaking Pattern") in 9 of 10 tries, even
/// after the retry named the problem: 4 of 5 stories fell back to the template
/// over the headline alone. The headline only has to name the strength, which
/// code already decides, so code writes it.
///
/// Sentence case, 3 to 6 words, no name, no level, no trend claim except in
/// the "improving" list (the trend is about scoring efficiency, so only the
/// scoring headlines use it).
const Map<String, List<String>> kStoryHeadlines = {
  'scoring': [
    'Making good use of shots',
    'Turning shots into points',
    'A reliable scorer taking shape',
  ],
  'scoring_improving': [
    'Making more of every shot',
    'Shot choices paying off more',
    'Scoring efficiency on the way up',
  ],
  'playmaking': [
    'Setting teammates up to score',
    'Creating for others, game after game',
    'Taking care of the ball',
  ],
  'disruption': [
    'Doing the work that wins games',
    'Steals, blocks and rebounds add up',
    'Effort that shows up every game',
  ],
  'consistency': [
    'Showing up game after game',
    'Building a steady base',
    'Steady work, every game',
  ],
};

/// The headline for one story: stable for the same [seed] (the player id in
/// the app), varied across players.
String storyHeadlineFor(PlayerInsightInput p, {String? seed}) {
  final strength = strengthFocusFor(p);
  final key = strength == 'scoring' && p.trendDirectionPpsa == 'improving'
      ? 'scoring_improving'
      : strength;
  final options = kStoryHeadlines[key] ?? kStoryHeadlines['consistency']!;
  var h = 0;
  for (final c in (seed ?? p.firstName).codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return options[h % options.length];
}

String _trendLine(String? t) => switch (t) {
  'improving' =>
    'improving compared with the 5 games before. Mention it in one short clause.',
  'declining' =>
    'declining a little compared with the 5 games before. Mention it in one short, gentle, honest clause. Do not say improving.',
  _ =>
    'stable compared with the 5 games before. Mention it in one short clause. Do not say improving or declining.',
};

String buildPlayerInsightOdPrompt(PlayerInsightInput p) {
  final strength = strengthFocusFor(p);
  return '''Facts about ${p.firstName}'s last 5 games:
- Player: ${p.firstName}${p.position == null ? '' : ', ${p.position}'}${p.ageBand == null ? '' : ', ${p.ageBand}'}
- Main strength: ${_strengthWords(strength)}. Evidence: ${strengthEvidenceFor(p, strength)}
- Scoring efficiency trend: ${_trendLine(p.trendDirectionPpsa)}
- Area to grow: ${growthAreaFor(p, strength)}

Write:
- whats_working: 1 to 2 sentences, at most 35 words, on the main strength, using the evidence number and the trend clause. Use the first name.
- needs_development: 1 sentence, at most 25 words, on the area to grow, framed as the next layer.
- growth_edge: one sentence, at most 18 words, naming one in-game moment a parent can watch for that tests the area to grow.

Return JSON: {"whats_working": "...", "needs_development": "...", "growth_edge": "..."}''';
}

/// v5-od left the final period off some story fields; add it in code.
String _endSentence(String s) {
  final t = s.trimRight();
  if (t.isEmpty || RegExp(r'[.!?]$').hasMatch(t)) return t;
  return '$t.';
}

/// Reply -> stored shape. headline, trend_direction and strength_focus come
/// from code; a headline in the reply is ignored.
PlayerInsightResult parsePlayerInsightOdResponse(
  String raw,
  PlayerInsightInput p, {
  String? seed,
}) {
  final parsed = decodeInsightReply(raw);
  final edge = parsed['growth_edge'];
  final working = _endSentence(stripEmDashes(parsed['whats_working']));
  if (working.trim().isEmpty) {
    throw const FormatException('reply has no whats_working');
  }
  return PlayerInsightResult(
    headline: storyHeadlineFor(p, seed: seed),
    whatsWorking: working,
    needsDevelopment: _endSentence(stripEmDashes(parsed['needs_development'])),
    trendDirection: p.trendDirectionPpsa ?? 'stable',
    strengthFocus: strengthFocusFor(p),
    growthEdge: (edge == null || edge == '')
        ? null
        : _endSentence(stripEmDashes(edge)),
  );
}
