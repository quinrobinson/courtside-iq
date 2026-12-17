// v8-od: what the first on-device note on Quin's iPhone (LF10, 2026-12-17)
// got wrong, pinned. A 13-point game at a scoring level was summarised as
// "1 rebound and effort", the note said "1 rebound in effort plus
// disruption", and it closed with "as the game continues".

import 'package:courtside_i_q/courtside_iq/game_metrics.dart';
import 'package:courtside_i_q/courtside_iq/insight_prompts.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_prompts.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_reply_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shaped like the iPhone game: 13 points on 8 shots and 3 free throws and
/// 1 rebound. (The real game also had a steal and a block, which put defense
/// and hustle at Solid; here they are left out so that area reached no level
/// and the stay-on-the-highlight rule can be pinned too.)
GameInsightInput jada() => const GameInsightInput(
  firstName: 'Jada',
  ageBand: '11U-13U',
  position: 'Guard',
  points: 13,
  fgAttempt: 8,
  ftAttempt: 3,
  assist: 0,
  turnover: 1,
  steal: 0,
  block: 0,
  offReb: 0,
  defReb: 1,
);

GameInsightResult reply(String text, GameInsightInput g) => GameInsightResult(
  text: text,
  summary: gameSummaryFor(g, seed: 'g1'),
  highlightMetric: 'ppsa',
  tierContext: g.ppsaTierValue?.label,
);

void main() {
  test('the iPhone game is a scoring highlight with defense unrated', () {
    expect(jada().ppsaTierValue, isNotNull);
    expect(jada().disruptTierValue, isNull);
    expect(jada().astTovTierValue, isNull);
  });

  group('prompt', () {
    test(
      'leaves out areas that reached no level when there is a highlight',
      () {
        final p = buildGameInsightOdPrompt(jada(), seed: 'g1');
        expect(p, isNot(contains('Defense and hustle:')));
        expect(p, isNot(contains('Playmaking:')));
        expect(p, isNot(contains('rebound')));
        expect(p, contains('Highlight: Scoring'));
        expect(p, contains('stay on it'));
      },
    );

    test('a quieter game keeps every line', () {
      const quiet = GameInsightInput(
        firstName: 'Jada',
        ageBand: '11U-13U',
        position: 'Guard',
        points: 2,
        fgAttempt: 6,
        ftAttempt: 0,
        assist: 1,
        turnover: 2,
        steal: 0,
        block: 0,
        offReb: 0,
        defReb: 2,
      );
      final p = buildGameInsightOdPrompt(quiet, seed: 'g1');
      expect(p, contains('Playmaking:'));
      expect(p, contains('Defense and hustle:'));
    });

    test('never shows the model the app labels', () {
      expect(
        kGameInsightOdSystemPrompt,
        isNot(contains('Effort + Disruption')),
      );
      expect(
        buildGameInsightOdPrompt(jada(), seed: 'g1'),
        isNot(contains('Effort + Disruption')),
      );
    });

    test('asks only for the text', () {
      final p = buildGameInsightOdPrompt(jada(), seed: 'g1');
      expect(p, contains('{"text": "..."}'));
      expect(p, isNot(contains('summary')));
    });
  });

  group('summary written in code', () {
    test('leads with the highlight, never a count from an unrated area', () {
      for (var i = 0; i < 30; i++) {
        final s = gameSummaryFor(jada(), seed: 'game$i')!;
        expect(s.toLowerCase(), isNot(contains('rebound')));
        expect(s.toLowerCase(), isNot(contains('effort')));
      }
    });

    test('fits the row, has no name, no period, and is stable per game', () {
      final seen = <String>{};
      for (var i = 0; i < 60; i++) {
        for (final g in [
          jada(),
          const GameInsightInput(
            firstName: 'Ava',
            ageBand: '14U-18U',
            position: 'Forward',
            points: 4,
            fgAttempt: 6,
            ftAttempt: 0,
            assist: 6,
            turnover: 1,
            steal: 5,
            block: 2,
            offReb: 4,
            defReb: 9,
          ),
        ]) {
          final s = gameSummaryFor(g, seed: 'x$i');
          expect(s, isNotNull);
          expect(s!.length, lessThanOrEqualTo(40));
          expect(s, isNot(contains(g.firstName)));
          expect(s.endsWith('.'), isFalse);
          expect(s, isNot(contains('—')));
          expect(s, gameSummaryFor(g, seed: 'x$i'), reason: 'stable');
          seen.add(s);
        }
      }
      expect(seen.length, greaterThan(3), reason: 'varies across games');
    });

    test('never names a level the game did not reach', () {
      // v8-od's first draft had "Good use of shot chances", which the check
      // read as a Good level on games that only reached Solid.
      for (final level in ['Solid', 'Good', 'Elite']) {
        for (var i = 0; i < 30; i++) {
          final s = gameSummaryFor(jada(), seed: 'y$i')!;
          if (s.contains(level)) {
            expect(jada().ppsaTierValue!.label, level, reason: s);
          }
        }
      }
    });

    test('no highlight: no summary, so the app derives the row line', () {
      const quiet = GameInsightInput(
        firstName: 'Jada',
        ageBand: '11U-13U',
        position: 'Guard',
        points: 0,
        fgAttempt: 6,
        ftAttempt: 0,
        assist: 0,
        turnover: 2,
        steal: 0,
        block: 0,
        offReb: 0,
        defReb: 0,
      );
      expect(gameSummaryFor(quiet, seed: 'g1'), isNull);
    });
  });

  group('reply check', () {
    test('the note the iPhone actually wrote is refused, for all three', () {
      final problems = checkGameReply(
        reply(
          'Jada made good use of shot attempts with 13 points, showing a '
          'strong connection between attempts and results. The 1 rebound in '
          'effort plus disruption marks a step toward more consistent presence '
          'on the boards. Keep building on the small gains as the game '
          'continues.',
          jada(),
        ),
        jada(),
      );
      expect(problems.any((p) => p.contains('app labels')), isTrue);
      expect(problems.any((p) => p.contains('still going on')), isTrue);
      expect(problems.any((p) => p.contains('Stay on the highlight')), isTrue);
    });

    test('a note that stays on the scoring passes', () {
      final level = jada().ppsaTierValue!.label;
      expect(
        checkGameReply(
          reply(
            'Jada turned 11 shot attempts into 13 points, $level level '
            'scoring. Choosing good shots like that is a habit that grows '
            'with every game.',
            jada(),
          ),
          jada(),
        ),
        isEmpty,
      );
    });

    test('PPSA and AST/TOV are refused as labels', () {
      final problems = checkGameReply(
        reply(
          'Jada had a strong PPSA with 13 points. That AST/TOV will come.',
          jada(),
        ),
        jada(),
      );
      expect(problems.any((p) => p.contains('app labels')), isTrue);
    });
  });
}
