// Checks an on-device reply against the facts it was written from
// (local-first plan, LF5, prompts v6-od and later).
//
// Why: in the v5-od iPhone run the prompt was right but the model still said
// things that were not true. "Even without scoring" for a 17-point game,
// effort and disruption for a game with 0 steals, blocks and rebounds, and
// rebounds "rated Elite". A better prompt lowers how often that happens; only
// code can promise it never reaches a parent.
//
// Each check returns a short problem in plain words. The caller retries once
// with the problems listed; if the second reply still fails, the app shows the
// template fallback instead (LF14). An empty list means the reply can be shown.
//
// Pure Dart: no Flutter, no Supabase.

import 'game_metrics.dart';
import 'insight_prompts.dart';

/// Gendered words only: the app stores no gender, so these are always a
/// guess. "they" is left alone: in these notes it nearly always means the
/// numbers ("the 6 rebounds ... they show").
final _gendered = RegExp(
  r'\b(he|she|him|her|his|hers|himself|herself)\b',
  caseSensitive: false,
);

/// Phrases the model leaned on again and again (v5-od: "worth celebrating"
/// 5 times in 20 games, the summary "Scoring efficiency shines" 5 times), and
/// overclaims a 7-point game cannot carry.
const List<String> kOnDeviceStockPhrases = [
  'worth celebrating',
  'shines',
  'incredible',
  'remarkable',
  'exceptional',
  'outstanding',
  'proving',
  'own ability',
  'convert effort into results',
  'outcome',
  'a strong sign of growth',
];

/// Game situations the model cannot know from a box score. "focus" is not
/// here: v6-od used it almost only as a verb ("Next game, focus on..."), which
/// is fine, and refusing it caused 4 needless retries in 20 games.
final _invented = RegExp(
  r'\b(fast ?breaks?|final (minutes?|moments?|seconds?)|in the paint|'
  r'perimeter|backcourt|baseline|every possession|stayed focused|attitude|'
  r'under pressure|late in the game|crunch time|front of the court|'
  r'get(ting)? open|in transition|off the ball)\b',
  caseSensitive: false,
);

/// Stray punctuation inside the text: a space before a comma, doubled
/// punctuation, or a comma straight after a full stop.
final _strayPunctuation = RegExp(r'\s[,;:.]|[,;:]{2}|[.!?]\s*[,;:]');

/// "said there was no scoring" phrasings.
final _noScoring = RegExp(
  r"\b(without scoring|no scoring|no points|scoreless|did not score|"
  r"didn't score|did not get on the scoreboard)\b",
  caseSensitive: false,
);

/// Words that claim effort or disruption happened.
final _effortClaim = RegExp(
  r'\b(effort|disrupt\w*|steals?|blocks?|rebounds?|boards|glass|defen[cs]\w*)\b',
  caseSensitive: false,
);

/// A count next to what it counts: "17 points", "4 assists".
final _countPair = RegExp(
  r'\b(\d+) (points?|assists?|turnovers?|steals?|blocks?|rebounds?)\b',
  caseSensitive: false,
);

/// Broken grammar seen on the phone: "That 15 points", "trust in own ability"
/// (v5-od), "and a level effort and disruption" (v6-od, a level with its
/// name missing).
final _badGrammar = RegExp(
  r'\b(that|this) \d+ (points|rebounds|assists|steals|blocks)\b'
  r'|\b(in|of) own\b'
  r'|\ba level (effort|scoring|playmaking|disruption)\b',
  caseSensitive: false,
);

/// The app's own area labels, which read as jargon to a parent (v7-od on the
/// iPhone: "1 rebound in effort plus disruption").
final _appLabels = RegExp(
  r'\b(disrupt\w*|ppsa|ast ?/ ?tov|effort (plus|\+|and) )',
  caseSensitive: false,
);

/// Writing as if the game were still going on. The note is read after the
/// game (v7-od: "keep building on the small gains as the game continues").
final _gameStillGoing = RegExp(
  r'\b(as the game (continues|goes on|progresses|wears on)|'
  r'rest of (the|this) game|later in (the|this) game|'
  r'(second|first) half|(first|second|third|fourth) quarter)\b',
  caseSensitive: false,
);

/// Filler that points back at the game instead of saying something new.
/// Once reads fine; Gemma 4 E2B on the iPhone (2026-12-21) padded a 15-point
/// note with "This shows... This game demonstrates... this game shows", so
/// two or more in one note are refused.
final _selfReference = RegExp(
  r'\bthis (game )?(shows|showed|demonstrates|demonstrated|highlights|'
  r'reflects|proves|means)\b|\bthis game\b',
  caseSensitive: false,
);

/// Words belonging to each area, for the stay-on-the-highlight check. Points
/// and scoring are always allowed: every note may say what was scored.
/// "pass" is not here: a defense note may fairly look ahead to outlet passes.
final _areaWords = {
  'ast_tov': RegExp(
    r'\b(assists?|turnovers?|playmaking|setting up teammates)\b',
    caseSensitive: false,
  ),
  'disrupt': RegExp(
    r'\b(steals?|blocks?|rebounds?|boards|glass|defen[cs]e|hustle)\b',
    caseSensitive: false,
  ),
};

/// "they" and friends for the player (v8-od: "how they handle scoring").
/// Checked in the game note only, where the prompt now asks for "those" or
/// "these" when the numbers are meant.
final _theyForPlayer = RegExp(
  r'\b(they|them|their|theirs|themselves)\b',
  caseSensitive: false,
);

int _words(String? s) =>
    (s ?? '').trim().isEmpty ? 0 : s!.trim().split(RegExp(r'\s+')).length;

String _singular(String noun) {
  final n = noun.toLowerCase();
  return n.endsWith('s') ? n.substring(0, n.length - 1) : n;
}

/// [situational] is the prose that must not describe game situations. For a
/// player story that leaves out growth_edge, whose whole job is to name one
/// in-game moment to watch for.
List<String> _sharedChecks(String prose, {String? situational}) {
  final problems = <String>[];
  final pron = {
    for (final m in _gendered.allMatches(prose)) m.group(0)!.toLowerCase(),
  };
  if (pron.isNotEmpty) {
    problems.add(
      'Used ${pron.join(', ')} for the player. Use the first name instead.',
    );
  }
  final lower = prose.toLowerCase();
  final stock = [
    for (final p in kOnDeviceStockPhrases)
      // Whole words only: "improving" must not match "proving".
      if (RegExp('\\b${RegExp.escape(p)}\\b').hasMatch(lower)) p,
  ];
  if (stock.isNotEmpty) {
    problems.add(
      'Avoid these phrases: ${stock.map((s) => '"$s"').join(', ')}.',
    );
  }
  final inv = {
    for (final m in _invented.allMatches(situational ?? prose))
      m.group(0)!.toLowerCase(),
  };
  if (inv.isNotEmpty) {
    problems.add(
      'Described things the box score cannot show (${inv.join(', ')}).',
    );
  }
  if (RegExp(r'\brated\b', caseSensitive: false).hasMatch(prose)) {
    problems.add(
      'Said a count was "rated". Levels belong to a whole area, never to one count.',
    );
  }
  if (RegExp(r'\bsolid\b').hasMatch(prose)) {
    problems.add(
      'Used lowercase "solid". Solid is a level name; use another word.',
    );
  }
  if (_badGrammar.hasMatch(prose)) {
    problems.add(
      'A phrase is ungrammatical (like "That 15 points" or "in own").',
    );
  }
  if (_strayPunctuation.hasMatch(prose)) {
    problems.add(
      'Has stray punctuation (like " ," or ",,"). Use normal punctuation.',
    );
  }
  return problems;
}

/// Problems in a per-game reply, or an empty list when it can be shown.
List<String> checkGameReply(GameInsightResult r, GameInsightInput g) {
  final prose = '${r.text} ${r.summary ?? ''}';
  final problems = _sharedChecks(prose);

  if (!r.text.toLowerCase().contains(g.firstName.toLowerCase())) {
    problems.add('Did not use the first name, ${g.firstName}.');
  }

  if (g.points > 0 && _noScoring.hasMatch(prose)) {
    problems.add(
      'Said there was no scoring, but ${g.firstName} scored ${g.points} points.',
    );
  }

  final rebounds = g.offReb + g.defReb;
  if (g.steal + g.block + rebounds == 0 && _effortClaim.hasMatch(prose)) {
    problems.add(
      'Described effort, defense or rebounding, but there were 0 steals, '
      '0 blocks and 0 rebounds.',
    );
  }

  final actual = {
    'point': g.points,
    'assist': g.assist,
    'turnover': g.turnover,
    'steal': g.steal,
    'block': g.block,
  };
  for (final m in _countPair.allMatches(r.text)) {
    final n = int.parse(m.group(1)!);
    final what = _singular(m.group(2)!);
    final ok = what == 'rebound'
        ? (n == rebounds || n == g.offReb || n == g.defReb)
        : actual[what] == n;
    if (!ok) {
      problems.add('Said ${m.group(0)}, which is not in the facts.');
    }
  }

  // Level names must be levels this game actually reached.
  final reached = {
    g.ppsaTierValue?.label,
    g.astTovTierValue?.label,
    g.disruptTierValue?.label,
  }.whereType<String>().toSet();
  for (final level in const ['Solid', 'Good', 'Elite']) {
    if (RegExp('\\b$level\\b').hasMatch(prose) && !reached.contains(level)) {
      problems.add('Said $level level, but no area reached $level this game.');
    }
  }

  final labels = {
    for (final m in _appLabels.allMatches(prose)) m.group(0)!.trim(),
  };
  if (labels.isNotEmpty) {
    problems.add(
      'Used app labels (${labels.join(', ')}). Say it in plain words: '
      'scoring, setting up teammates, defense and hustle.',
    );
  }
  if (_gameStillGoing.hasMatch(prose)) {
    problems.add('Wrote as if the game were still going on. It is over.');
  }

  if (_theyForPlayer.hasMatch(r.text)) {
    problems.add(
      'Used they, them or their. Use ${g.firstName}\'s name, and "those" '
      'for the numbers.',
    );
  }

  // Stay on the highlight: with one, no other area is mentioned. v7-od padded
  // a 13-point game with "1 rebound"; v8-od padded with areas that did reach
  // a level ("the 1 rebound shows there is room to grow") and wrote "a level
  // of playmaking" in a note about scoring.
  final highlight = pickHighlightMetric(
    ppsa: g.ppsaTierValue,
    disrupt: g.disruptTierValue,
    astTov: g.astTovTierValue,
  );
  if (highlight != null) {
    for (final area in _areaWords.keys) {
      if (area != highlight && _areaWords[area]!.hasMatch(r.text)) {
        problems.add(
          area == 'disrupt'
              ? 'Mentioned defense, steals, blocks or rebounds. Stay on the '
                    'highlight.'
              : 'Mentioned playmaking, assists or turnovers. Stay on the '
                    'highlight.',
        );
      }
    }
  }

  if (_selfReference.allMatches(r.text).length >= 2) {
    problems.add(
      'Repeated "this game" or "this shows". Say each thing once, then say '
      'something new.',
    );
  }

  final sentences = RegExp(r'[.!?](\s|$)').allMatches(r.text.trim()).length;
  if (sentences < 2 || sentences > 3) {
    problems.add('Write 2 or 3 sentences (this has $sentences).');
  }
  return problems;
}

/// Problems in a player-story reply, or an empty list when it can be shown.
List<String> checkPlayerReply(PlayerInsightResult r, PlayerInsightInput p) {
  // The headline is written in code from v7-od, so it is not checked here.
  final prose = [
    r.whatsWorking,
    r.needsDevelopment,
    r.growthEdge ?? '',
  ].join(' ');
  final problems = _sharedChecks(
    prose,
    situational: '${r.whatsWorking} ${r.needsDevelopment}',
  );

  if (!r.whatsWorking.toLowerCase().contains(p.firstName.toLowerCase())) {
    problems.add('whats_working did not use the first name, ${p.firstName}.');
  }
  for (final (label, text, cap) in [
    ('whats_working', r.whatsWorking, 40),
    ('needs_development', r.needsDevelopment, 30),
    ('growth_edge', r.growthEdge, 22),
  ]) {
    final w = _words(text);
    if (w == 0 || w > cap) {
      problems.add('$label must be 1 to $cap words (this has $w).');
    }
  }

  // v9-od: "Effort and disruption have averaged a Good level 10.5".
  final labels = {
    for (final m in _appLabels.allMatches(prose)) m.group(0)!.trim(),
  };
  if (labels.isNotEmpty) {
    problems.add(
      'Used app labels (${labels.join(', ')}). Say it in plain words: '
      'scoring, playmaking, defense and hustle.',
    );
  }

  final trend = p.trendDirectionPpsa ?? 'stable';
  if (trend != 'improving' &&
      RegExp(
        r'\b(improv\w*|rising|climb\w*|on the rise|trending up\w*)\b',
        caseSensitive: false,
      ).hasMatch(prose)) {
    problems.add('Said scoring is improving, but the trend is $trend.');
  }
  return problems;
}

/// The follow-up prompt for the one retry: the original prompt plus what was
/// wrong, in the model's terms.
String retryPrompt(String prompt, List<String> problems) =>
    '$prompt\n\nYour last reply had these problems:\n'
    '${problems.map((p) => '- $p').join('\n')}\n'
    'Write it again, fixing every one of them. Use only the facts above.';
