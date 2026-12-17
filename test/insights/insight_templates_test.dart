// LF14: the template notes must pass the same reply check as the iPhone's
// replies, in every combination, or a template could ship a mistake the model
// is not allowed to make.

import 'package:courtside_i_q/courtside_iq/game_metrics.dart';
import 'package:courtside_i_q/courtside_iq/insight_prompts.dart';
import 'package:courtside_i_q/courtside_iq/insights/insight_templates.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_prompts.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_reply_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// A spread of box scores: every count from quiet to big, in every age band.
Iterable<GameInsightInput> _games() sync* {
  // Quieter games, one for each positive the note can be built around:
  // points, assists, rebounds, a steal or block, shots only.
  for (final (pts, ast, stl, blk, reb) in [
    (4, 0, 0, 0, 0),
    (0, 2, 0, 0, 0),
    (0, 0, 0, 0, 2),
    (0, 0, 1, 0, 0),
    (0, 0, 0, 1, 0),
    (0, 0, 0, 0, 0),
  ]) {
    yield GameInsightInput(
      firstName: 'Maya',
      ageBand: null,
      position: 'Guard',
      points: pts,
      fgAttempt: 7,
      ftAttempt: 1,
      assist: ast,
      turnover: 2,
      steal: stl,
      block: blk,
      offReb: 0,
      defReb: reb,
    );
  }
  // Big defensive games, at every level, with no scoring level to compete.
  for (final stl in [2, 4, 6]) {
    for (final blk in [0, 2, 3]) {
      for (final reb in [3, 8, 12]) {
        yield GameInsightInput(
          firstName: 'Maya',
          ageBand: null,
          position: 'Forward',
          points: 2,
          fgAttempt: 6,
          ftAttempt: 0,
          assist: 0,
          turnover: 1,
          steal: stl,
          block: blk,
          offReb: reb ~/ 3,
          defReb: reb - reb ~/ 3,
        );
      }
    }
  }
  // Playmaking is only the highlight when no other area reached a level:
  // no age band (so no scoring level) and a quiet defensive game.
  for (final ast in [3, 4, 5, 6]) {
    for (final tov in [1, 2, 3, 4]) {
      yield GameInsightInput(
        firstName: 'Maya',
        ageBand: null,
        position: 'Guard',
        points: 4,
        fgAttempt: 6,
        ftAttempt: 0,
        assist: ast,
        turnover: tov,
        steal: 0,
        block: 0,
        offReb: 0,
        defReb: 0,
      );
    }
  }
  const bands = ['8U-10U', '11U-13U', '14U-18U', null];
  var i = 0;
  for (final band in bands) {
    for (final pts in [0, 2, 7, 13, 21]) {
      for (final fga in [0, 5, 9, 15]) {
        for (final ast in [0, 1, 2, 3, 4, 7]) {
          for (final stl in [0, 2, 5]) {
            i++;
            yield GameInsightInput(
              firstName: 'Maya',
              ageBand: band,
              position: 'Guard',
              points: pts,
              fgAttempt: fga,
              ftAttempt: i % 3,
              assist: ast,
              turnover: i % 4,
              steal: stl,
              block: i % 2,
              offReb: i % 3,
              defReb: (i * 7) % 9,
            );
          }
        }
      }
    }
  }
}

void main() {
  group('per-game template note', () {
    test('every combination passes the reply check', () {
      final seen = <String>{};
      var checked = 0;
      for (final g in _games().where((g) => !g.belowThreshold)) {
        for (var s = 0; s < 12; s++) {
          final r = gameTemplateNote(g, seed: 'game-$s');
          final problems = checkGameReply(r, g);
          expect(problems, isEmpty, reason: '${r.text}\n$problems');
          expect(r.text, isNot(contains('—')));
          expect(r.text, contains('Maya'));
          seen.add('${r.highlightMetric}/${r.tierContext}');
          checked++;
        }
      }
      // Every area at every level, and quiet games, were exercised.
      for (final m in ['ppsa', 'ast_tov', 'disrupt']) {
        for (final t in GameTier.values) {
          expect(seen, contains('$m/${t.label}'));
        }
      }
      expect(seen, contains('null/null'));
      expect(checked, greaterThan(1000));
    });

    test('the same game always reads the same; games vary', () {
      final g = _games().firstWhere(
        (g) => g.ppsaTierValue == GameTier.good && !g.belowThreshold,
      );
      expect(
        gameTemplateNote(g, seed: 'abc').text,
        gameTemplateNote(g, seed: 'abc').text,
      );
      final texts = {
        for (var s = 0; s < 40; s++) gameTemplateNote(g, seed: 'g$s').text,
      };
      expect(texts.length, greaterThan(10));
    });

    test('carries the code-written summary, highlight and level', () {
      for (final g in _games().where((g) => !g.belowThreshold).take(200)) {
        final r = gameTemplateNote(g, seed: 'x');
        final highlight = pickHighlightMetric(
          ppsa: g.ppsaTierValue,
          disrupt: g.disruptTierValue,
          astTov: g.astTovTierValue,
        );
        expect(r.highlightMetric, highlight);
        expect(r.summary, gameSummaryFor(g, seed: 'x'));
      }
    });

    test('"an Elite", never "a Elite"', () {
      for (final g in _games().where((g) => !g.belowThreshold)) {
        for (var s = 0; s < 12; s++) {
          expect(
            gameTemplateNote(g, seed: 's$s').text,
            isNot(contains('a Elite')),
          );
        }
      }
    });
  });

  group('player template story', () {
    PlayerInsightInput story({
      double astTov = 1.2,
      double disrupt = 5,
      int good = 1,
      int elite = 0,
      int solid = 3,
      String? trend = 'stable',
    }) => PlayerInsightInput(
      firstName: 'Jordan',
      ageBand: '11U-13U',
      position: 'Guard',
      totalGames: 9,
      rollingPpsa: 0.9,
      rollingAstTovRatio: astTov,
      rollingAssistsPerGame: 2,
      rollingDisruptScore: disrupt,
      rollingPointsPerGame: 8,
      ppsaGamesAboveSolid: solid,
      ppsaGamesAboveGood: good,
      ppsaGamesAboveElite: elite,
      trendDirectionPpsa: trend,
    );

    test('every strength, trend and growth area passes the reply check', () {
      final strengths = <String>{};
      for (final trend in ['improving', 'stable', 'declining', null]) {
        for (final p in [
          story(good: 4, elite: 2, trend: trend), // scoring
          story(good: 3, astTov: 2.5, trend: trend), // scoring, play grows
          story(astTov: 2.6, trend: trend), // playmaking
          story(disrupt: 14, trend: trend), // defense and hustle
          story(trend: trend), // consistency
          story(solid: 0, good: 0, trend: trend), // consistency, none yet
          story(good: 4, astTov: 3, disrupt: 15, trend: trend), // all good
        ]) {
          for (var s = 0; s < 12; s++) {
            final r = playerTemplateStory(p, seed: 'p$s');
            final problems = checkPlayerReply(r, p);
            expect(problems, isEmpty, reason: '${r.toJson()}\n$problems');
            expect(r.toJson().toString(), isNot(contains('—')));
            expect(r.whatsWorking, isNot(contains(' 0 of the last')));
            strengths.add(r.strengthFocus!);
          }
        }
      }
      expect(strengths, {'scoring', 'playmaking', 'disruption', 'consistency'});
    });

    test('uses the same headline, strength and growth area as on-device', () {
      final p = story(astTov: 2.6);
      final r = playerTemplateStory(p, seed: 'p1');
      expect(r.headline, storyHeadlineFor(p, seed: 'p1'));
      expect(r.strengthFocus, strengthFocusFor(p));
      expect(
        r.needsDevelopment,
        'The next layer is ${growthAreaFor(p, r.strengthFocus!)}.',
      );
    });
  });
}
