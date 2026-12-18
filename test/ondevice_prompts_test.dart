import 'package:courtside_i_q/courtside_iq/insight_prompts.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_prompts.dart';
import 'package:flutter_test/flutter_test.dart';

GameInsightInput _game({
  String? band = '14U-18U',
  int points = 17,
  int fga = 14,
  int fta = 6,
  int ast = 1,
  int tov = 2,
  int stl = 5,
  int blk = 0,
  int oreb = 1,
  int dreb = 4,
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

void main() {
  group('per-game v7-od and later', () {
    test('states the computed tier, and the stored labels come from code', () {
      // 17 / (14 + 0.44 * 6) = 1.02: Good for 14U-18U. The first iPhone run
      // wrote "Solid" for exactly this game.
      final g = _game();
      final prompt = buildGameInsightOdPrompt(g, seed: 'g06');
      expect(prompt, contains('made good use of shot attempts: Good level'));
      // v4-od got this number wrong in words 4 of 20 times; v5 never sends it.
      expect(prompt, isNot(contains('1.02')));
      expect(prompt, contains('Points: '));
      expect(prompt, contains('Highlight: Scoring, Good level'));

      final r = parseGameInsightOdResponse(
        '{"text":"Sam scored 17 — well done.","summary":"Sam efficient night.",'
        '"tier_context":"Solid","highlight_metric":"effort"}',
        g,
        seed: 'g06',
      );
      expect(r.text, 'Sam scored 17, well done.');
      // From v8-od the summary is written in code; the model's is ignored.
      expect(r.summary, gameSummaryFor(g, seed: 'g06'));
      expect(r.summary, isNot('Efficient night'));
      expect(r.tierContext, 'Good', reason: 'model labels are ignored');
      expect(r.highlightMetric, 'ppsa');
    });

    test('a game with no level is framed kindly and stores no labels', () {
      final g = _game(
        points: 0,
        fga: 8,
        fta: 1,
        ast: 0,
        tov: 2,
        stl: 0,
        oreb: 0,
        dreb: 0,
      );
      expect(
        buildGameInsightOdPrompt(g, seed: 'g14'),
        contains('Never mention levels that were not reached'),
      );
      final r = parseGameInsightOdResponse(
        '{"text":"Sam kept at it.","summary":"x"}',
        g,
      );
      expect(r.highlightMetric, isNull);
      expect(r.tierContext, isNull);
      // v5-od let the model pick the positive and it invented effort; now
      // code picks it: no points, assists, rebounds, steals or blocks, so
      // the 9 shots.
      expect(
        buildGameInsightOdPrompt(g, seed: 'g14'),
        contains('this real positive: 9 shot attempts'),
      );
      expect(quietGamePositive(_game(points: 0, ast: 0, stl: 0)), '5 rebounds');
    });

    test('the closing that produced "worth celebrating" is gone', () {
      for (var i = 0; i < 50; i++) {
        expect(gameClosingFor('g$i'), isNot(contains('celebrat')));
      }
    });

    test('no age band: no tier claimed for scoring', () {
      // A quieter game, so the scoring line is shown (from v9-od a game with
      // another highlight shows only the points).
      final prompt = buildGameInsightOdPrompt(
        _game(band: null, ast: 0, stl: 0, oreb: 0, dreb: 0),
        seed: 'x',
      );
      expect(
        prompt,
        contains('no efficiency level, only because the age is not known'),
      );
      expect(prompt, contains('Points: 17 scored.'));
      expect(prompt, isNot(contains('null')));
    });

    test('the closing varies across games but is stable per game', () {
      final closings = {
        for (var i = 1; i <= 20; i++)
          gameClosingFor('g${i.toString().padLeft(2, '0')}'),
      };
      expect(closings.length, greaterThan(1));
      expect(gameClosingFor('abc'), gameClosingFor('abc'));
    });

    test('a reply with no text is refused', () {
      expect(
        () => parseGameInsightOdResponse('{"summary":"x"}', _game()),
        throwsFormatException,
      );
    });
  });

  group('player story v7-od', () {
    PlayerInsightInput story({
      int good = 3,
      double astTov = 1.0,
      double apg = 1.2,
      double disrupt = 1.7,
      String trend = 'declining',
    }) => PlayerInsightInput(
      firstName: 'Sam',
      ageBand: '14U-18U',
      position: 'Guard',
      totalGames: 29,
      rollingPpsa: 1.4375,
      rollingAstTovRatio: astTov,
      rollingAssistsPerGame: apg,
      rollingDisruptScore: disrupt,
      rollingPointsPerGame: 5.8,
      ppsaGamesAboveSolid: 3,
      ppsaGamesAboveGood: good,
      ppsaGamesAboveElite: 1,
      trendDirectionPpsa: trend,
    );

    test(
      'a declining trend is spelled out and forbidden to be called improving',
      () {
        final prompt = buildPlayerInsightOdPrompt(story());
        expect(prompt, contains('declining'));
        expect(prompt, contains('Do not say improving'));
        expect(
          prompt,
          contains(
            'Good or better scoring efficiency in 3 of the last 5 games',
          ),
        );
      },
    );

    test('strength and growth area are decided in code and never the same', () {
      expect(strengthFocusFor(story()), 'scoring');
      expect(
        strengthFocusFor(story(good: 1, astTov: 2.5, apg: 1.0)),
        'playmaking',
      );
      expect(strengthFocusFor(story(good: 1, disrupt: 10.5)), 'disruption');
      expect(strengthFocusFor(story(good: 1)), 'consistency');
      expect(growthAreaFor(story(), 'scoring'), startsWith('playmaking'));
      expect(
        growthAreaFor(story(good: 1, astTov: 2.5), 'playmaking'),
        startsWith('scoring'),
      );
      // Strong everywhere (v5-od sent "effort and disruption" for a player
      // averaging 12.1): the next layer is creating more, never a strength.
      expect(
        growthAreaFor(story(astTov: 4.7, disrupt: 12.1), 'scoring'),
        'playmaking: creating more chances for teammates each game',
      );
    });

    test('a missing final period is added in code', () {
      final r = parsePlayerInsightOdResponse(
        '{"headline":"Making shots count","whats_working":"Sam is steady",'
        '"needs_development":"The next layer is passing.","growth_edge":"Watch the outlet"}',
        story(),
      );
      expect(r.whatsWorking, 'Sam is steady.');
      expect(r.needsDevelopment, 'The next layer is passing.');
      expect(r.growthEdge, 'Watch the outlet.');
    });

    test('trend and strength labels come from code, not the reply', () {
      final r = parsePlayerInsightOdResponse(
        '{"headline":"Sharp shooter","whats_working":"Sam — efficient.",'
        '"needs_development":"b","growth_edge":"c",'
        '"trend_direction":"improving","strength_focus":"disruption"}',
        story(),
      );
      expect(r.whatsWorking, 'Sam, efficient.');
      expect(r.trendDirection, 'declining');
      expect(r.strengthFocus, 'scoring');
      expect(r.headline, isNot('Sharp shooter'), reason: 'code writes it');
    });

    test('code writes the headline: 3 to 6 words, from the strength', () {
      // v6-od: the model wrote 2-word headlines in 9 of 10 tries.
      for (final list in kStoryHeadlines.values) {
        for (final h in list) {
          final n = h.split(' ').length;
          expect(n, inInclusiveRange(3, 6), reason: h);
          expect(h, isNot(contains('—')));
        }
      }
      final declining = storyHeadlineFor(story(), seed: 'p01');
      expect(kStoryHeadlines['scoring'], contains(declining));
      // Only an improving trend may get an "on the way up" headline.
      expect(
        kStoryHeadlines['scoring_improving'],
        contains(storyHeadlineFor(story(trend: 'improving'), seed: 'p01')),
      );
      expect(
        kStoryHeadlines['disruption'],
        contains(storyHeadlineFor(story(good: 1, disrupt: 10.5))),
      );
      // Same player, same headline; the prompt no longer asks for one.
      expect(storyHeadlineFor(story(), seed: 'p01'), declining);
      expect(buildPlayerInsightOdPrompt(story()), isNot(contains('headline')));
    });
  });

  test('stray punctuation after the last sentence is dropped (v7-od)', () {
    expect(
      trimTrailingJunk('Building consistency in scoring.  ,'),
      'Building consistency in scoring.',
    );
    expect(trimTrailingJunk('Keep going.'), 'Keep going.');
    expect(trimTrailingJunk('Mid, sentence'), 'Mid, sentence');
  });
}
