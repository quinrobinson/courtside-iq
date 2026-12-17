// Developer-only test run of the on-device model against today's Claude
// insights (local-first plan, LF4). Never runs in a store build: main.dart
// calls it only when kDebugMode and --dart-define=ONDEVICE_BAKEOFF=true.
//
// Each result is printed as base64 chunks, so the log survives line limits:
//   [bakeoff] <id> <part>/<total> <chunk>
// scripts/bakeoff/score.py puts them back together and builds the review page.

import 'dart:convert';
import 'dart:io' show Platform;

import '/courtside_iq/insight_prompts.dart';
import '/courtside_iq/ondevice_prompts.dart';
import '/courtside_iq/ondevice_reply_check.dart';
import 'bakeoff_cases.dart';
import 'ondevice_ai.dart';

const bool kOnDeviceBakeoff = bool.fromEnvironment('ONDEVICE_BAKEOFF');

/// Which prompts to test: the current on-device prompts (default,
/// [kOnDevicePromptVersion]) or 'v3' (Claude's live prompts, as in the first
/// iPhone run). On-device replies are checked against the facts and retried
/// once; v3 replies are not checked, so that run stays repeatable.
const String kOnDeviceBakeoffPrompt = String.fromEnvironment(
  'ONDEVICE_PROMPT',
  defaultValue: kOnDevicePromptVersion,
);

const _chunk = 700;

void _emit(String id, Map<String, Object?> payload) {
  final b64 = base64.encode(utf8.encode(jsonEncode(payload)));
  final total = (b64.length / _chunk).ceil();
  for (var i = 0; i < total; i++) {
    final end = (i + 1) * _chunk;
    // print, not debugPrint: debugPrint throttles and can drop lines.
    // ignore: avoid_print
    print(
      '[bakeoff] $id ${i + 1}/$total '
      '${b64.substring(i * _chunk, end > b64.length ? b64.length : end)}',
    );
  }
}

void _say(String line) {
  // ignore: avoid_print
  print('[bakeoff-info] $line');
}

Future<void> runOnDeviceBakeoff({
  OnDeviceAi ai = const OnDeviceAi(),
  String casesJson = kBakeoffCasesJson,
  String promptVersion = kOnDeviceBakeoffPrompt,
}) async {
  final od = promptVersion != 'v3';
  if (casesJson.isEmpty) {
    _say('No cases installed. Run scripts/bakeoff/install_cases.py first.');
    return;
  }
  final cases = jsonDecode(casesJson) as Map<String, dynamic>;
  final platform = Platform.isIOS
      ? 'ios'
      : Platform.isAndroid
      ? 'android'
      : 'test';

  var status = await ai.status();
  _say('platform=$platform model=$status');
  if (!status.available && status.reason == 'downloadable') {
    _say('Downloading Gemini Nano. This can take several minutes.');
    _say('download: ${await ai.download()}');
    status = await ai.status();
    _say('model=$status');
  }
  _say('prompts=$promptVersion');
  _emit('meta', {
    'platform': platform,
    'status': status.toString(),
    'prompt': promptVersion,
  });
  if (!status.available) {
    _say('Model not available on this phone, stopping.');
    _say('DONE');
    return;
  }

  for (final c in (cases['games'] as List).cast<Map<String, dynamic>>()) {
    final s = c['stats'] as Map<String, dynamic>;
    final input = GameInsightInput(
      firstName: c['name'] as String,
      ageBand: c['age_band'] as String?,
      position: c['position'] as String?,
      points: s['points'] as int,
      fgAttempt: s['fg_attempt'] as int,
      ftAttempt: s['ft_attempt'] as int,
      assist: s['assist'] as int,
      turnover: s['turnover'] as int,
      steal: s['steal'] as int,
      block: s['block'] as int,
      offReb: s['off_reb'] as int,
      defReb: s['def_reb'] as int,
    );
    final id = c['id'] as String;
    await _runOne(
      id: id,
      shape: od ? OnDeviceAiShape.gameOd : OnDeviceAiShape.game,
      prompt: od
          ? buildGameInsightOdPrompt(input, seed: id)
          : buildGameInsightUserPrompt(input),
      system: od ? kGameInsightOdSystemPrompt : kGameInsightSystemPrompt,
      ai: ai,
      parse: (raw) {
        if (!od) {
          return (
            json: parseGameInsightResponse(raw, input).toJson(),
            problems: const <String>[],
          );
        }
        final r = parseGameInsightOdResponse(raw, input, seed: id);
        return (json: r.toJson(), problems: checkGameReply(r, input));
      },
    );
  }

  for (final c in (cases['players'] as List).cast<Map<String, dynamic>>()) {
    final s = c['snapshot'] as Map<String, dynamic>;
    double? d(String k) => (s[k] as num?)?.toDouble();
    final input = PlayerInsightInput(
      firstName: c['name'] as String,
      ageBand: c['age_band'] as String?,
      position: c['position'] as String?,
      totalGames: c['total_games'] as int,
      rollingPpsa: d('rolling_ppsa'),
      rollingAstTovRatio: d('rolling_ast_tov_ratio'),
      rollingAssistsPerGame: d('rolling_assists_per_game'),
      rollingDisruptScore: d('rolling_disrupt_score'),
      rollingPointsPerGame: d('rolling_points_per_game'),
      ppsaGamesAboveSolid: s['ppsa_games_above_solid'] as int?,
      ppsaGamesAboveGood: s['ppsa_games_above_good'] as int?,
      ppsaGamesAboveElite: s['ppsa_games_above_elite'] as int?,
      trendDirectionPpsa: s['trend_direction_ppsa'] as String?,
    );
    await _runOne(
      id: c['id'] as String,
      shape: od ? OnDeviceAiShape.playerOd : OnDeviceAiShape.player,
      prompt: od
          ? buildPlayerInsightOdPrompt(input)
          : buildPlayerInsightUserPrompt(input),
      system: od ? kPlayerInsightOdSystemPrompt : kPlayerInsightSystemPrompt,
      ai: ai,
      parse: (raw) {
        if (!od) {
          return (
            json: parsePlayerInsightResponse(raw).toJson(),
            problems: const <String>[],
          );
        }
        final r = parsePlayerInsightOdResponse(raw, input);
        return (json: r.toJson(), problems: checkPlayerReply(r, input));
      },
    );
  }
  _say('DONE');
}

typedef _Checked = ({Map<String, Object?> json, List<String> problems});

/// One case: generate, check, and if the check finds problems, retry once
/// with them listed. A reply that still has problems is kept for the review
/// page but marked `fallback`: in the app it would be replaced by a template
/// (LF14) and never shown.
Future<void> _runOne({
  required String id,
  required OnDeviceAiShape shape,
  required String system,
  required String prompt,
  required OnDeviceAi ai,
  required _Checked Function(String raw) parse,
}) async {
  final watch = Stopwatch()..start();
  String? raw;
  _Checked? result;
  List<String> firstProblems = const [];
  String? firstRaw;
  var attempts = 0;
  String? error;
  try {
    attempts = 1;
    raw = await ai.generate(system: system, prompt: prompt, shape: shape);
    result = parse(raw);
    if (result.problems.isNotEmpty) {
      firstProblems = result.problems;
      firstRaw = raw;
      attempts = 2;
      try {
        final raw2 = await ai.generate(
          system: system,
          prompt: retryPrompt(prompt, result.problems),
          shape: shape,
        );
        final second = parse(raw2);
        raw = raw2;
        result = second;
      } catch (_) {
        // Keep the first reply; it is still marked as needing the fallback.
      }
    }
  } catch (e) {
    error = '$e';
  }
  watch.stop();
  final fallback = result != null && result.problems.isNotEmpty;
  _say(
    '$id ${error != null ? 'FAILED' : (fallback ? 'fallback' : 'ok')} '
    'in ${watch.elapsedMilliseconds} ms ($attempts '
    '${attempts == 1 ? 'try' : 'tries'})',
  );
  _emit(id, {
    'id': id,
    'ms': watch.elapsedMilliseconds,
    'raw': raw,
    'parsed': result?.json,
    'error': error,
    'attempts': attempts,
    'first_problems': firstProblems,
    'first_raw': firstRaw,
    'problems': result?.problems ?? const <String>[],
    'fallback': fallback,
  });
}
