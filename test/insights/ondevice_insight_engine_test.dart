// The on-device insight engine (LF13): generate, check against the facts,
// retry once, give up cleanly. The model is a fake that replays set replies.

import 'dart:async';
import 'dart:convert';

import 'package:courtside_i_q/courtside_iq/insight_prompts.dart';
import 'package:courtside_i_q/courtside_iq/insights/insight_templates.dart';
import 'package:courtside_i_q/courtside_iq/insights/ondevice_insight_engine.dart';
import 'package:courtside_i_q/courtside_iq/ondevice_prompts.dart';
import 'package:flutter_test/flutter_test.dart';

/// A made-up game: 17 points on 15 shots, 4 assists, no turnovers.
GameInsightInput game({int fga = 13, String? band = '14U-18U'}) =>
    GameInsightInput(
      firstName: 'Sam',
      ageBand: band,
      position: 'Guard',
      points: 17,
      fgAttempt: fga,
      ftAttempt: 2,
      assist: 4,
      turnover: 0,
      steal: 6,
      block: 0,
      offReb: 0,
      defReb: 0,
    );

PlayerInsightInput story() => const PlayerInsightInput(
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
  trendDirectionPpsa: 'stable',
);

final goodGame = jsonEncode({
  'text':
      'Sam ran the offense with 4 assists and 0 turnovers, Elite level '
      'playmaking. Taking care of the ball like that is what earns more '
      'chances to create.',
  'summary': 'Sharp passing',
});

// Wrong: Sam scored 17.
final badGame = jsonEncode({
  'text':
      'Sam had 4 assists, Elite level playmaking. Even without scoring, '
      'creating for others matters.',
  'summary': 'Sharp passing',
});

final goodStory = jsonEncode({
  'whats_working':
      'Sam has made good use of shots in 3 of the last 5 games, holding steady.',
  'needs_development': 'The next layer is playmaking: reading when to pass.',
  'growth_edge': 'After a rebound, watch where Sam looks first.',
});

class FakeModel {
  FakeModel(this.replies, {this.available = true});

  final List<Object> replies; // a String reply, or an Exception to throw
  bool available;
  final prompts = <String>[];
  final shapes = <String>[];

  OnDeviceInsightEngine engine({Duration? timeout}) => OnDeviceInsightEngine(
    isAvailable: () async => available,
    generate: ({required system, required prompt, required shape}) async {
      prompts.add(prompt);
      shapes.add(shape);
      final next = replies.removeAt(0);
      if (next is Exception) throw next;
      if (next == 'hang') return Completer<String>().future;
      return next as String;
    },
    timeout: timeout ?? kOnDeviceReplyTimeout,
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 17, 18);

  group('per-game note', () {
    test('the insight records whichever model wrote it', () async {
      var writer = 'gemma-4-e2b';
      final m = FakeModel([goodGame, goodGame]);
      final e = OnDeviceInsightEngine(
        isAvailable: () async => true,
        generate: m.engine().generate,
        modelNow: () => writer,
      );
      expect((await e.gameInsight(game(), seed: 'g1', now: now))!['model'],
          'gemma-4-e2b');
      writer = kAppleFoundationModel;
      expect((await e.gameInsight(game(), seed: 'g1', now: now))!['model'],
          kAppleFoundationModel);
    });

    test('a good first reply is stored in the Edge Function shape', () async {
      final m = FakeModel([goodGame]);
      final r = await m.engine().gameInsight(game(), seed: 'g1', now: now);
      expect(m.prompts, hasLength(1));
      expect(m.shapes.single, 'gameOd');
      expect(r, isNotNull);
      expect(r!['model'], kAppleFoundationModel);
      expect(r['prompt_version'], kOnDevicePromptVersion);
      expect(r['version'], 1);
      expect(r['below_threshold'], false);
      expect(r['age_band'], '14U-18U');
      expect(r['fallback_band'], false);
      expect(r['text'], contains('4 assists'));
      expect(r['generated_at'], '2026-12-17T18:00:00.000Z');
      for (final k in ['summary', 'highlight_metric', 'tier_context']) {
        expect(r.containsKey(k), isTrue, reason: k);
      }
    });

    test('a wrong reply is retried once with its problems listed', () async {
      final m = FakeModel([badGame, goodGame]);
      final r = await m.engine().gameInsight(game(), seed: 'g1', now: now);
      expect(m.prompts, hasLength(2));
      expect(m.prompts.last, contains('Your last reply had these problems'));
      expect(r!['text'], contains('4 assists'));
    });

    test('two wrong replies: the template note instead', () async {
      final m = FakeModel([badGame, badGame]);
      final r = await m.engine().gameInsight(game(), seed: 'g1');
      expect(r!['model'], kTemplateModel);
      expect(r['prompt_version'], kTemplatePromptVersion);
      expect(r['text'], gameTemplateNote(game(), seed: 'g1').text);
      expect(m.prompts, hasLength(2));
    });

    test('a reply that is not JSON gets the retry too', () async {
      final m = FakeModel(['Sure! Here is the note.', goodGame]);
      final r = await m.engine().gameInsight(game(), seed: 'g1');
      expect(r, isNotNull);
      expect(m.prompts.last, contains('JSON'));
    });

    test('no model on the phone: the template, and no prompt sent', () async {
      final m = FakeModel([goodGame], available: false);
      final r = await m.engine().gameInsight(game(), seed: 'g1');
      expect(r!['model'], kTemplateModel);
      expect(r['below_threshold'], false);
      expect(m.prompts, isEmpty);
    });

    test('a model error gives the template', () async {
      final m = FakeModel([Exception('model crashed')]);
      expect(
        (await m.engine().gameInsight(game(), seed: 'g1'))!['model'],
        kTemplateModel,
      );
    });

    test('a reply that never comes times out', () async {
      final m = FakeModel(['hang']);
      final engine = m.engine(timeout: const Duration(milliseconds: 20));
      expect(
        (await engine.gameInsight(game(), seed: 'g1'))!['model'],
        kTemplateModel,
      );
    });

    test('under the shot minimum: the placeholder, no model run', () async {
      final m = FakeModel([]);
      final r = await m.engine().gameInsight(game(fga: 1), seed: 'g1');
      expect(m.prompts, isEmpty);
      expect(r!['below_threshold'], true);
      expect(r['text'], isNull);
      expect(r['model'], isNull);
    });

    test('no birth date is stored as the fallback band', () async {
      final m = FakeModel([goodGame]);
      final r = await m.engine().gameInsight(game(band: null), seed: 'g1');
      expect(r!['age_band'], isNull);
      expect(r['fallback_band'], true);
    });
  });

  group('player story', () {
    test('a good reply is stored with the code-written fields', () async {
      final m = FakeModel([goodStory]);
      final r = await m.engine().playerStory(story(), seed: 'p1', now: now);
      expect(m.shapes.single, 'playerOd');
      expect(r!['version'], 2);
      expect(r['model'], kAppleFoundationModel);
      expect(r['headline'], storyHeadlineFor(story(), seed: 'p1'));
      expect(r['trend_direction'], 'stable');
      expect(r['strength_focus'], strengthFocusFor(story()));
      expect(r['games_included_count'], 5);
      expect(r['below_threshold'], false);
      expect(r['whats_working'], startsWith('Sam has made good use'));
    });

    test(
      'a story that claims improvement on a stable trend is retried',
      () async {
        final wrong = jsonEncode({
          'whats_working':
              'Sam is improving, with good use of shots in 3 of 5 games.',
          'needs_development':
              'The next layer is playmaking: reading when to pass.',
          'growth_edge': 'After a rebound, watch where Sam looks first.',
        });
        final m = FakeModel([wrong, wrong]);
        final r = await m.engine().playerStory(story(), seed: 'p1');
        expect(r!['model'], kTemplateModel);
        expect(
          r['whats_working'],
          playerTemplateStory(story(), seed: 'p1').whatsWorking,
        );
        expect(m.prompts, hasLength(2));
      },
    );
  });
}
