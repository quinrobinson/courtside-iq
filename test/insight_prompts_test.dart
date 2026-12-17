import 'dart:convert';
import 'dart:io';

import 'package:courtside_i_q/courtside_iq/insight_prompts.dart';
import 'package:flutter_test/flutter_test.dart';

/// The goldens come from running the Edge Functions' own prompt code
/// (scripts/bakeoff/prompt_goldens.ts). If this fails after a prompt change
/// in TypeScript, re-run that script and port the change.
void main() {
  final goldens =
      jsonDecode(
            File(
              'test/fixtures/insight_prompt_goldens.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  GameInsightInput gameFrom(Map<String, dynamic> c) => GameInsightInput(
    firstName: c['first_name'] as String,
    ageBand: c['age_band'] as String?,
    position: c['position'] as String?,
    points: c['points'] as int,
    fgAttempt: c['fg_attempt'] as int,
    ftAttempt: c['ft_attempt'] as int,
    assist: c['assist'] as int,
    turnover: c['turnover'] as int,
    steal: c['steal'] as int,
    block: c['block'] as int,
    offReb: c['off_reb'] as int,
    defReb: c['def_reb'] as int,
  );

  group('per-game prompt matches the Edge Function', () {
    final cases = (goldens['games'] as List).cast<Map<String, dynamic>>();
    for (var i = 0; i < cases.length; i++) {
      test('case ${i + 1}', () {
        final g = gameFrom(cases[i]['input'] as Map<String, dynamic>);
        expect(kGameInsightSystemPrompt, cases[i]['system']);
        expect(buildGameInsightUserPrompt(g), cases[i]['user']);
        expect(
          pickHighlightMetric(
            ppsa: g.ppsaTierValue,
            disrupt: g.disruptTierValue,
            astTov: g.astTovTierValue,
          ),
          cases[i]['highlight_fallback'],
        );
      });
    }
  });

  group('player prompt matches the Edge Function', () {
    final cases = (goldens['players'] as List).cast<Map<String, dynamic>>();
    for (var i = 0; i < cases.length; i++) {
      test('case ${i + 1}', () {
        final c = cases[i]['input'] as Map<String, dynamic>;
        final s = c['snapshot'] as Map<String, dynamic>;
        final p = PlayerInsightInput(
          firstName: c['first_name'] as String,
          ageBand: c['age_band'] as String?,
          position: c['position'] as String?,
          totalGames: c['total_games'] as int,
          rollingPpsa: (s['rolling_ppsa'] as num?)?.toDouble(),
          rollingAstTovRatio: (s['rolling_ast_tov_ratio'] as num?)?.toDouble(),
          rollingAssistsPerGame: (s['rolling_assists_per_game'] as num?)
              ?.toDouble(),
          rollingDisruptScore: (s['rolling_disrupt_score'] as num?)?.toDouble(),
          rollingPointsPerGame: (s['rolling_points_per_game'] as num?)
              ?.toDouble(),
          ppsaGamesAboveSolid: s['ppsa_games_above_solid'] as int?,
          ppsaGamesAboveGood: s['ppsa_games_above_good'] as int?,
          ppsaGamesAboveElite: s['ppsa_games_above_elite'] as int?,
          trendDirectionPpsa: s['trend_direction_ppsa'] as String?,
        );
        expect(kPlayerInsightSystemPrompt, cases[i]['system']);
        expect(buildPlayerInsightUserPrompt(p), cases[i]['user']);
      });
    }
  });

  group('response clean-up', () {
    const maya = GameInsightInput(
      firstName: 'Maya',
      ageBand: '11U-13U',
      position: 'Guard',
      points: 13,
      fgAttempt: 12,
      ftAttempt: 4,
      assist: 0,
      turnover: 0,
      steal: 1,
      block: 1,
      offReb: 6,
      defReb: 0,
    );

    test('strips fences, em dashes and the name from the summary', () {
      final r = parseGameInsightResponse(
        '```json\n{"text":"Maya was strong — really strong.",'
        '"summary":"Maya\'s energy on the glass stood out.",'
        '"highlight_metric":"effort","tier_context":"Elite"}\n```',
        maya,
      );
      expect(r.text, 'Maya was strong, really strong.');
      expect(r.summary, 'Energy on the glass stood out');
      expect(r.highlightMetric, 'effort');
      expect(r.tierContext, 'Elite');
    });

    test('"none" from guided generation and a missing metric fall back', () {
      final r = parseGameInsightResponse(
        '{"text":"Good game.","summary":"none at all, this is far too long to '
        'ever fit on one game row line","highlight_metric":"none",'
        '"tier_context":"none"}',
        maya,
      );
      expect(r.summary, isNull);
      expect(
        r.highlightMetric,
        pickHighlightMetric(
          ppsa: maya.ppsaTierValue,
          disrupt: maya.disruptTierValue,
          astTov: maya.astTovTierValue,
        ),
      );
      expect(r.tierContext, isNull);
    });

    test('a reply that is not JSON, or has no text, is refused', () {
      expect(
        () => parseGameInsightResponse('Sure! Here it is', maya),
        throwsFormatException,
      );
      expect(
        () => parseGameInsightResponse('{"summary":"x"}', maya),
        throwsFormatException,
      );
      expect(
        () => parseGameInsightResponse('[1,2]', maya),
        throwsFormatException,
      );
    });

    test('player story: dashes stripped, empty growth edge is null', () {
      final r = parsePlayerInsightResponse(
        '{"headline":"Maya — the Connector","whats_working":"a",'
        '"needs_development":"b","trend_direction":"stable",'
        '"strength_focus":"none","growth_edge":""}',
      );
      expect(r.headline, 'Maya, the Connector');
      expect(r.strengthFocus, isNull);
      expect(r.growthEdge, isNull);
    });

    test('thresholds match the Edge Functions', () {
      expect(maya.belowThreshold, isFalse);
      const fourShots = GameInsightInput(
        firstName: 'A',
        ageBand: null,
        position: null,
        points: 2,
        fgAttempt: 3,
        ftAttempt: 1,
        assist: 0,
        turnover: 0,
        steal: 0,
        block: 0,
        offReb: 0,
        defReb: 0,
      );
      expect(fourShots.belowThreshold, isTrue);
      expect(
        const PlayerInsightInput(
          firstName: 'A',
          ageBand: null,
          position: null,
          totalGames: 4,
        ).belowThreshold,
        isTrue,
      );
    });
  });
}
