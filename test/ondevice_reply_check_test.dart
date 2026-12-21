// The on-device reply check (v6-od and later). Each failure here is a made-up game shaped like one
// the v5-od iPhone run actually produced (the real cases stay out of this
// public repo).

import 'package:courtside_i_q/courtside_iq/insight_prompts.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_prompts.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_reply_check.dart';
import 'package:flutter_test/flutter_test.dart';

GameInsightInput _game({
  String? band = '14U-18U',
  int points = 17,
  int fga = 13,
  int fta = 2,
  int ast = 4,
  int tov = 0,
  int stl = 6,
  int blk = 0,
  int oreb = 0,
  int dreb = 0,
}) => GameInsightInput(
  firstName: 'Sam',
  ageBand: band,
  position: 'Guard',
  points: points,
  fgAttempt: fga,
  ftAttempt: fta,
  assist: ast,
  turnover: tov,
  steal: stl,
  block: blk,
  offReb: oreb,
  defReb: dreb,
);

GameInsightResult _reply(String text, {String? summary = 'Sharp passing'}) =>
    GameInsightResult(
      text: text,
      summary: summary,
      highlightMetric: null,
      tierContext: null,
    );

PlayerInsightInput _story({String trend = 'stable'}) => PlayerInsightInput(
  firstName: 'Sam',
  ageBand: '11U-13U',
  position: 'Guard',
  totalGames: 12,
  rollingPpsa: 0.83,
  rollingAstTovRatio: 1.7,
  rollingAssistsPerGame: 1.0,
  rollingDisruptScore: 6.9,
  rollingPointsPerGame: 5.8,
  ppsaGamesAboveSolid: 4,
  ppsaGamesAboveGood: 3,
  ppsaGamesAboveElite: 1,
  trendDirectionPpsa: trend,
);

PlayerInsightResult _storyReply({
  String headline = 'Making every shot count',
  String working =
      "Sam has made good use of shots in 3 of the last 5 games, holding steady.",
  String next = 'The next layer is playmaking: reading when to pass.',
  String? edge = 'After a rebound, watch where Sam looks first.',
}) => PlayerInsightResult(
  headline: headline,
  whatsWorking: working,
  needsDevelopment: next,
  trendDirection: 'stable',
  strengthFocus: 'scoring',
  growthEdge: edge,
);

void main() {
  group('story app labels (v10-od)', () {
    test('a story quoting the disruption score is refused', () {
      // The v9-od iPhone run wrote exactly this.
      final problems = checkPlayerReply(
        _storyReply(
          working:
              'Sam has shown a Good level scoring efficiency in 4 of the last '
              '5 games. Effort and disruption have averaged a Good level 10.5 '
              'across the last five games.',
        ),
        _story(),
      );
      expect(problems.join(), contains('Used app labels'));
    });

    test('the story prompt names no app label and no raw score', () {
      final s = _story();
      for (final focus in ['scoring', 'playmaking', 'disruption', 'other']) {
        expect(strengthEvidenceFor(s, focus), isNot(contains('isruption')));
      }
      expect(growthAreaFor(s, 'scoring'), isNot(contains('isruption')));
      expect(
        kPlayerInsightOdSystemPrompt,
        isNot(contains('Effort + Disruption')),
      );
    });
  });

  group('per-game reply check', () {
    test('a clean reply passes', () {
      final problems = checkGameReply(
        _reply(
          'Sam ran the offense with 4 assists and 0 turnovers, Elite level '
          'playmaking. Taking care of the ball like that is what earns more '
          'chances to create.',
        ),
        _game(),
      );
      expect(problems, isEmpty);
    });

    test('"without scoring" for a game with points is refused', () {
      final problems = checkGameReply(
        _reply(
          'Sam had 4 assists, Elite level playmaking. Even without scoring, '
          'creating for others matters.',
        ),
        _game(band: null),
      );
      expect(problems.join(), contains('scored 17 points'));
    });

    test('effort claimed with 0 steals, blocks and rebounds is refused', () {
      final problems = checkGameReply(
        _reply(
          'Sam had a quiet game but stayed involved in the effort and '
          'disruption part of the play. Next game is a fresh start.',
          summary: 'Quiet start',
        ),
        _game(points: 0, fga: 8, fta: 1, ast: 0, tov: 2, stl: 0),
      );
      expect(problems.join(), contains('0 steals, 0 blocks and 0 rebounds'));
    });

    test('a count that is "rated" is refused', () {
      final problems = checkGameReply(
        _reply(
          'Sam had 6 steals and 0 rebounds, both rated Elite. Sam also had '
          '4 assists.',
        ),
        _game(),
      );
      expect(problems.join(), contains('"rated"'));
    });

    test('guessed pronouns are refused, and from v9-od "they" too', () {
      expect(
        checkGameReply(
          _reply(
            'Sam had 4 assists. He also had 6 steals, and his defense helped.',
          ),
          _game(),
        ).join(),
        contains('he, his'),
      );
      expect(
        checkGameReply(
          _reply(
            'Sam had 4 assists and 0 turnovers, Elite level playmaking. '
            'Those show real care with the ball.',
          ),
          _game(),
        ),
        isEmpty,
      );
      // v8-od wrote "how they handle scoring" about the player. The prompt
      // now asks for "those" for the numbers, so "they" is refused outright.
      expect(
        checkGameReply(
          _reply(
            'Sam had 4 assists and 0 turnovers, Elite level playmaking. '
            'They show real care with the ball.',
          ),
          _game(),
        ).join(),
        contains('they, them or their'),
      );
    });

    test('a wrong number is refused, rebounds may be split or combined', () {
      final g = _game(oreb: 2, dreb: 7);
      expect(
        checkGameReply(
          _reply('Sam had 5 assists and 9 rebounds. That is real work.'),
          g,
        ).join(),
        contains('5 assists'),
      );
      expect(
        checkGameReply(
          _reply(
            'Sam had 9 rebounds, 7 on the defensive glass. That is real work.',
          ),
          g,
        ),
        isEmpty,
      );
    });

    test('stock phrases, invented context and broken grammar are refused', () {
      final problems = checkGameReply(
        _reply(
          'Sam showed incredible playmaking with 4 assists. That 4 assists is '
          'worth celebrating, and Sam can push fast breaks next game.',
        ),
        _game(),
      );
      final all = problems.join(' ');
      expect(all, contains('"worth celebrating"'));
      expect(all, contains('"incredible"'));
      expect(all, contains('fast breaks'));
      expect(all, contains('ungrammatical'));
    });

    test('a level the game did not reach is refused', () {
      // 20 / 12 = 1.67: Elite scoring; playmaking and effort not rated.
      final problems = checkGameReply(
        _reply('Sam scored 20 points, Good level. Sam also had 1 assist.'),
        _game(points: 20, fga: 12, fta: 0, ast: 1, tov: 2, stl: 0),
      );
      expect(problems.join(), contains('Good'));
    });

    test('"focus on" as advice is allowed (v7-od)', () {
      expect(
        checkGameReply(
          _reply(
            'Sam had 4 assists, setting up teammates. Next game, focus on '
            'keeping the ball moving.',
          ),
          _game(),
        ),
        isEmpty,
      );
    });

    test('stray punctuation inside the text is refused (v7-od)', () {
      expect(
        checkGameReply(
          _reply('Sam had 4 assists , setting up teammates. Keep it going.'),
          _game(),
        ).join(),
        contains('stray punctuation'),
      );
    });

    test('a level with its name missing is refused (v6-od g16)', () {
      expect(
        checkGameReply(
          _reply(
            'Sam had 6 steals and a level effort and disruption. Keep it going.',
          ),
          _game(),
        ).join(),
        contains('ungrammatical'),
      );
    });

    test('"this game shows" twice is refused, once is fine (Gemma, 2026-12-21)', () {
      final padded = checkGameReply(
        _reply(
          'Sam ran the offense with 4 assists and 0 turnovers, Elite level '
          'playmaking. This shows Sam can run an offense. This game '
          'demonstrates where Sam is growing.',
        ),
        _game(),
      );
      expect(padded.join(), contains('Repeated "this game"'));

      final once = checkGameReply(
        _reply(
          'Sam ran the offense with 4 assists and 0 turnovers, Elite level '
          'playmaking. This game shows how taking care of the ball earns more '
          'chances to create.',
        ),
        _game(),
      );
      expect(once.join(), isNot(contains('Repeated')));
    });

    test('one sentence is too few', () {
      expect(
        checkGameReply(_reply('Sam had 4 assists.'), _game()).join(),
        contains('2 or 3 sentences'),
      );
    });
  });

  group('player story check', () {
    test('a clean story passes', () {
      expect(checkPlayerReply(_storyReply(), _story()), isEmpty);
    });

    test('the headline is not checked: code writes it from v7-od', () {
      expect(
        checkPlayerReply(_storyReply(headline: 'Scoring Edge'), _story()),
        isEmpty,
      );
    });

    test('improving is refused when the trend is stable or declining', () {
      final problems = checkPlayerReply(
        _storyReply(
          working: 'Sam is improving, with good use of shots in 3 of 5 games.',
        ),
        _story(trend: 'declining'),
      );
      expect(problems.join(), contains('trend is declining'));
      expect(
        checkPlayerReply(
          _storyReply(
            working:
                'Sam is improving, with good use of shots in 3 of 5 games.',
          ),
          _story(trend: 'improving'),
        ),
        isEmpty,
      );
    });

    test('the growth edge may name a moment; the other fields may not', () {
      expect(
        checkPlayerReply(
          _storyReply(
            edge: 'After a stop, watch the first pass to the baseline.',
          ),
          _story(),
        ),
        isEmpty,
      );
      expect(
        checkPlayerReply(
          _storyReply(next: 'The next layer is reading fast breaks.'),
          _story(),
        ).join(),
        contains('fast breaks'),
      );
    });

    test('an over-long growth edge is refused', () {
      expect(
        checkPlayerReply(
          _storyReply(edge: List.filled(23, 'word').join(' ')),
          _story(),
        ).join(),
        contains('growth_edge must be 1 to 22 words'),
      );
    });
  });

  test('the retry prompt keeps the original and lists every problem', () {
    final p = retryPrompt('Facts:\n- Points: 3', ['one', 'two']);
    expect(p, startsWith('Facts:\n- Points: 3'));
    expect(p, contains('- one\n- two'));
  });
}
