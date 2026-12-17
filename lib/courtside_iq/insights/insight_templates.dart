// Template notes - local-first LF14.
//
// The per-game note and the 5-game player story, written by code from the
// same facts the on-device model gets. Used when the model is missing (older
// iPhones, every Android phone until Gemini Nano is tested) or when its reply
// fails the fact check twice (about 4 in 20 games in the v10-od iPhone run).
//
// Each note is built from slots (opening, what the level means, closing) with
// several options each. The option is picked from a hash of the seed (the
// game id, or the player id for the story), so the same game always reads the
// same and a season of games does not repeat itself. Copy approved by Quin on
// 2026-12-17: docs/lf14-template-copy.md.
//
// Every combination must pass the same reply check as the model's replies;
// test/insights/insight_templates_test.dart holds it to that.
//
// Pure Dart, no Flutter or platform imports.

import '/courtside_iq/game_metrics.dart';
import '/courtside_iq/insight_prompts.dart';
import '/courtside_iq/ondevice_prompts.dart';

/// What the stored insight says made it, beside 'apple-fm' and the Claude ids.
const String kTemplateModel = 'template';

/// Bump when the template copy changes, so stored notes can be told apart.
const String kTemplatePromptVersion = 'tpl-v1';

int _hash(String seed) {
  var h = 7;
  for (final c in seed.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// One option from [options], stable for [seed] and [slot]. Each slot hashes
/// its own key, so the slots vary independently of each other.
String _pick(List<String> options, String seed, String slot) =>
    options[_hash('$seed/$slot') % options.length];

String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// "a Good level", "an Elite level".
String _aLevel(GameTier t) => '${t == GameTier.elite ? 'an' : 'a'} ${t.label}';

String _turnovers(int n) => switch (n) {
  0 => 'no turnovers',
  1 => 'just 1 turnover',
  _ => 'only $n turnovers',
};

/// "2 steals and 5 rebounds", "1 block, 3 steals and 6 rebounds": only what
/// happened, in a fixed order.
String _joinAnd(List<String> parts) => switch (parts.length) {
  0 => '',
  1 => parts.single,
  _ => '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}',
};

String _defenseCounts(GameInsightInput g) {
  final rebounds = g.offReb + g.defReb;
  return _joinAnd([
    if (g.steal > 0) _count(g.steal, 'steal', 'steals'),
    if (g.block > 0) _count(g.block, 'block', 'blocks'),
    if (rebounds > 0) _count(rebounds, 'rebound', 'rebounds'),
  ]);
}

// ---------------------------------------------------------------------------
// Per-game note
// ---------------------------------------------------------------------------

List<String> _openings(String metric, GameInsightInput g, GameTier t) {
  final n = g.firstName;
  final level = t.label;
  return switch (metric) {
    'ppsa' => [
      '$n scored ${g.points} points, and that is $level level scoring efficiency.',
      '$n finished with ${g.points} points at ${_aLevel(t)} level for scoring efficiency.',
      '$n turned shot attempts into ${g.points} points, which is $level level scoring.',
      '$n put up ${g.points} points and made good use of shot attempts, ${_aLevel(t)} level game for scoring.',
    ],
    'ast_tov' => [
      '$n had ${_count(g.assist, 'assist', 'assists')} and ${_turnovers(g.turnover)}, which is $level level playmaking.',
      '$n set up teammates for ${_count(g.assist, 'assist', 'assists')} with ${_turnovers(g.turnover)}, ${_aLevel(t)} level game for playmaking.',
      'With ${_count(g.assist, 'assist', 'assists')} and ${_turnovers(g.turnover)}, $n reached ${_aLevel(t)} level in playmaking.',
    ],
    _ => [
      '$n had ${_defenseCounts(g)}, which is $level level defense and hustle.',
      '$n added ${_defenseCounts(g)} for ${_aLevel(t)} level game in defense and hustle.',
      'With ${_defenseCounts(g)}, $n reached ${_aLevel(t)} level in defense and hustle.',
    ],
  };
}

List<String> _meanings(String metric, GameTier t, String n) => switch ((
  metric,
  t,
)) {
  ('ppsa', GameTier.solid) => [
    'Solid is the first level, and it means the shots $n takes are starting to pay off.',
    "That is a real foundation: more of $n's shots are turning into points.",
    "Reaching Solid means $n's shot choices are working, and there is room to build from here.",
  ],
  ('ppsa', GameTier.good) => [
    'Getting to Good means $n is choosing shots that pay off more often than not.',
    'That kind of efficiency comes from good shot choices, not just taking more shots.',
    'Good efficiency means $n is making each attempt count.',
  ],
  ('ppsa', _) => [
    "Elite efficiency means very few of $n's shots went to waste.",
    'That is the top of the three levels, and it comes from choosing good shots.',
    'Scoring this efficiently is the highest level the app measures.',
  ],
  ('ast_tov', GameTier.solid) => [
    'Solid playmaking means $n is creating for teammates while mostly taking care of the ball.',
    'That is the first level, and it shows $n is looking for teammates, not just the basket.',
    "Reaching Solid means $n's passes are helping teammates score.",
  ],
  ('ast_tov', GameTier.good) => [
    'That balance of creating for teammates and protecting the ball is what Good playmaking looks like.',
    'Good playmaking means $n is making more good passes than mistakes.',
    'Getting to Good shows $n is seeing the floor and trusting teammates.',
  ],
  ('ast_tov', _) => [
    'Creating that much while giving the ball away so rarely is Elite level decision making.',
    'Elite playmaking means $n made the right pass far more often than not.',
    'That is the top of the three levels, and it comes from smart, careful passing.',
  ],
  (_, GameTier.solid) => [
    'That work does not depend on shots falling, and it is a steady place for $n to build from.',
    'Solid is the first level, and it shows $n is staying involved on both ends.',
    'Reaching Solid means $n is adding to the team in ways the points column does not show.',
  ],
  (_, GameTier.good) => [
    'Good defense and hustle means $n was involved in plays that do not show up in the points column.',
    'Getting to Good shows $n is working for the ball, not waiting for it.',
    'That kind of effort is a real strength, and it does not depend on shots falling.',
  ],
  _ => [
    "Elite effort like this is one of the most reliable parts of any player's game, and $n brought it.",
    'That is the top of the three levels, and it comes from wanting the ball every play.',
    'Elite defense and hustle means $n kept making winning plays all game.',
  ],
};

List<String> _closings(String metric, String n) => switch (metric) {
  'ppsa' => [
    'Next game, see whether that efficiency holds as the shots keep coming.',
    "Games like this show where $n's scoring is headed.",
    'Keep an eye on how those shot choices carry into the next game.',
  ],
  'ast_tov' => [
    'Every assist is a good read, and those reads add up over a season.',
    'Next game, look for more of those assists.',
    'Games like this show how $n is growing as a teammate who makes others better.',
  ],
  _ => [
    'Next game, see whether that effort carries over.',
    'Effort like this tends to travel from game to game.',
    'Games like this show how much $n gives the team without needing to score.',
  ],
};

/// The quieter game's opening, built on the same positive the model is
/// given (quietGamePositive in ondevice_prompts.dart picks the same order).
String _quietOpening(GameInsightInput g) {
  final n = g.firstName;
  final rebounds = g.offReb + g.defReb;
  final shots = g.fgAttempt + g.ftAttempt;
  if (g.points > 0) {
    return '$n scored ${_count(g.points, 'point', 'points')} in this game.';
  }
  if (g.assist > 0) {
    return '$n set up teammates for ${_count(g.assist, 'assist', 'assists')}.';
  }
  if (rebounds > 0) {
    return '$n pulled down ${_count(rebounds, 'rebound', 'rebounds')}.';
  }
  if (g.steal + g.block > 0) {
    return '$n added ${_joinAnd([if (g.steal > 0) _count(g.steal, 'steal', 'steals'), if (g.block > 0) _count(g.block, 'block', 'blocks')])}.';
  }
  if (shots > 0) {
    return '$n kept looking for a shot, with ${_count(shots, 'attempt', 'attempts')}.';
  }
  return '$n put in another game of work.';
}

const List<String> _quietMiddles = [
  'Not every game reaches a level, and that is a normal part of growing as a player.',
  'Quieter games are part of every season, and each one still counts toward the bigger picture.',
  'Staying involved when the numbers are small is part of how players grow.',
];

List<String> _quietClosings(String n) => [
  "The trends on $n's profile show where things are heading over time.",
  'Each game adds to the picture of where $n is growing.',
];

/// The template note for one game, as a [GameInsightResult]. Same summary,
/// highlight and level as the on-device note would carry. Call only for a
/// game at or over the shot minimum; the caller keeps the below-threshold
/// placeholder as it is.
GameInsightResult gameTemplateNote(GameInsightInput g, {required String seed}) {
  final highlight = pickHighlightMetric(
    ppsa: g.ppsaTierValue,
    disrupt: g.disruptTierValue,
    astTov: g.astTovTierValue,
  );
  final String text;
  GameTier? tier;
  if (highlight == null) {
    text = [
      _quietOpening(g),
      _pick(_quietMiddles, seed, 'quiet-middle'),
      _pick(_quietClosings(g.firstName), seed, 'quiet-close'),
    ].join(' ');
  } else {
    tier = switch (highlight) {
      'ppsa' => g.ppsaTierValue,
      'ast_tov' => g.astTovTierValue,
      _ => g.disruptTierValue,
    }!;
    text = [
      _pick(_openings(highlight, g, tier), seed, 'open'),
      _pick(_meanings(highlight, tier, g.firstName), seed, 'mean'),
      _pick(_closings(highlight, g.firstName), seed, 'close'),
    ].join(' ');
  }
  return GameInsightResult(
    text: text,
    summary: gameSummaryFor(g, seed: seed),
    highlightMetric: highlight,
    tierContext: tier?.label,
  );
}

// ---------------------------------------------------------------------------
// Player story
// ---------------------------------------------------------------------------

String _whatsWorking(PlayerInsightInput p, String strength) {
  final n = p.firstName;
  final good = p.ppsaGamesAboveGood ?? 0;
  final elite = p.ppsaGamesAboveElite ?? 0;
  final solid = p.ppsaGamesAboveSolid ?? 0;
  return switch (strength) {
    'scoring' =>
      '$n has made good use of shots in $good of the last 5 games'
          '${elite > 0 ? ', with $elite at an Elite level' : ''}.',
    'playmaking' =>
      '$n has averaged ${(p.rollingAstTovRatio ?? 0).toStringAsFixed(1)} assists for every turnover across the last 5 games, creating for teammates while taking care of the ball.',
    'disruption' =>
      "$n's defense and hustle has stayed at a Good level across the last 5 games, through steals, blocks and rebounds.",
    // Never "in 0 of the last 5 games": no level reached yet is still a base.
    _ when solid == 0 =>
      '$n has played each of the last 5 games, building the base the next level grows from.',
    _ =>
      '$n has reached at least a Solid level of scoring efficiency in $solid of the last 5 games, a steady base.',
  };
}

String _trendSentence(String? trend) => switch (trend) {
  'improving' =>
    'Scoring efficiency is moving up compared with the 5 games before.',
  'declining' =>
    'Scoring efficiency is a little lower than the 5 games before, a normal part of any season.',
  _ => 'Scoring efficiency is holding steady compared with the 5 games before.',
};

List<String> _growthEdges(String growthArea, String n) {
  if (growthArea.startsWith('playmaking')) {
    return [
      'When a defender closes in on $n, watch where the ball goes next.',
      'After $n grabs a rebound, watch whether the first look is up the floor to a teammate.',
      'When a drive gets cut off, watch whether $n finds the open teammate.',
    ];
  }
  if (growthArea.startsWith('scoring')) {
    return [
      'Watch whether $n passes up a rushed shot for a better one.',
      'Notice which shots $n takes when a defender is close.',
      "Watch how many of $n's shots come in rhythm, right off a catch.",
    ];
  }
  return [
    'After every shot goes up, watch whether $n heads for the rebound.',
    'Notice how quickly $n gets back on defense after a turnover.',
    "Watch for $n's hands in the passing lanes.",
  ];
}

/// The template story, as a [PlayerInsightResult]. Headline, strength and
/// growth area come from the same code the on-device story uses. [seed] is
/// the player id.
PlayerInsightResult playerTemplateStory(
  PlayerInsightInput p, {
  required String seed,
}) {
  final strength = strengthFocusFor(p);
  final growth = growthAreaFor(p, strength);
  return PlayerInsightResult(
    headline: storyHeadlineFor(p, seed: seed),
    whatsWorking:
        '${_whatsWorking(p, strength)} ${_trendSentence(p.trendDirectionPpsa)}',
    needsDevelopment: 'The next layer is $growth.',
    trendDirection: p.trendDirectionPpsa ?? 'stable',
    strengthFocus: strength,
    growthEdge: _pick(_growthEdges(growth, p.firstName), seed, 'edge'),
  );
}
