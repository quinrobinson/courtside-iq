// On-device insights - local-first LF13.
//
// Writes the per-game note and the 5-game player story with the phone's own
// model, in the same stored shape the Edge Functions write, so every screen
// reads them unchanged.
//
// Every reply is checked against the facts in code (ondevice_reply_check.dart,
// from the LF5 bake-off). A reply with problems gets ONE retry with the
// problems listed; if that still fails, or the model is missing, slow or
// errors, the note is written from the LF14 templates instead
// (insight_templates.dart), stored with model 'template'. So a game at or over
// the shot minimum always gets a note, on every phone.
//
// Pure Dart: the model is passed in as two functions, so this file has no
// Flutter or platform imports and is tested with a fake model.

import '/courtside_iq/insight_prompts.dart';
import '/courtside_iq/insights/insight_templates.dart';
import '/courtside_iq/ondevice_prompts.dart';
import '/courtside_iq/ondevice_reply_check.dart';

/// Runs one prompt on the phone's model and returns the raw reply.
///
/// [shape] names the reply format the platform side asks for: `gameOd` or
/// `playerOd` (OnDeviceAiShape in lib/backend/ondevice_ai/ondevice_ai.dart).
typedef OnDeviceGenerate =
    Future<String> Function({
      required String system,
      required String prompt,
      required String shape,
    });

/// What the stored insight says made it, so the mix can be counted later.
/// The Edge Functions store the Claude model id here.
const String kAppleFoundationModel = 'apple-fm';

/// A reply slower than this is treated as a failure. The iPhone bake-off
/// averaged 1.8 s and never went past 5 s.
const Duration kOnDeviceReplyTimeout = Duration(seconds: 30);

class OnDeviceInsightEngine {
  const OnDeviceInsightEngine({
    required this.isAvailable,
    required this.generate,
    this.model = kAppleFoundationModel,
    this.modelNow,
    this.timeout = kOnDeviceReplyTimeout,
  });

  /// Asked before every generation: Apple Intelligence can be switched off,
  /// or the model still downloading, at any time.
  final Future<bool> Function() isAvailable;
  final OnDeviceGenerate generate;
  final String model;

  /// Which model is writing right now, when the app can pick between more
  /// than one (the built-in model or the downloaded one). Read after
  /// [isAvailable] and stored with the insight. Null means always [model].
  final String Function()? modelNow;
  String get _model => modelNow?.call() ?? model;
  final Duration timeout;

  /// The `game_insights` JSON for one game, as generate-game-insight stores
  /// it: the model's note, or the template note when the model is missing or
  /// its reply fails the check twice.
  ///
  /// Under the shot minimum no model runs: the below-threshold placeholder is
  /// returned, exactly as the Edge Function stores it.
  Future<Map<String, Object?>?> gameInsight(
    GameInsightInput g, {
    required String seed,
    DateTime? now,
  }) async {
    final base = <String, Object?>{
      'version': 1,
      'prompt_version': kOnDevicePromptVersion,
      'generated_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'age_band': g.ageBand,
      'fallback_band': g.ageBand == null,
    };
    if (g.belowThreshold) {
      return {
        ...base,
        'model': null,
        'text': null,
        'summary': null,
        'highlight_metric': null,
        'tier_context': null,
        'below_threshold': true,
      };
    }

    final r = await _checked<GameInsightResult>(
      system: kGameInsightOdSystemPrompt,
      prompt: buildGameInsightOdPrompt(g, seed: seed),
      shape: 'gameOd',
      parse: (raw) => parseGameInsightOdResponse(raw, g, seed: seed),
      check: (r) => checkGameReply(r, g),
    );
    if (r == null) {
      return {
        ...base,
        'prompt_version': kTemplatePromptVersion,
        'model': kTemplateModel,
        ...gameTemplateNote(g, seed: seed).toJson(),
        'below_threshold': false,
      };
    }
    return {...base, 'model': _model, ...r.toJson(), 'below_threshold': false};
  }

  /// The `insight_json` for the player story, as generate-player-insight
  /// stores it: the model's story, or the template story when the model is
  /// missing or its reply fails the check twice. The caller handles
  /// the under-5-games placeholder; this is only reached with a snapshot.
  ///
  /// [seed] picks between the code-written headlines; the app passes the
  /// player id so different players get different headlines.
  Future<Map<String, Object?>?> playerStory(
    PlayerInsightInput p, {
    required String seed,
    DateTime? now,
  }) async {
    final r = await _checked<PlayerInsightResult>(
      system: kPlayerInsightOdSystemPrompt,
      prompt: buildPlayerInsightOdPrompt(p),
      shape: 'playerOd',
      parse: (raw) => parsePlayerInsightOdResponse(raw, p, seed: seed),
      check: (r) => checkPlayerReply(r, p),
    );
    final fromTemplate = r == null;
    return {
      'version': 2,
      'model': fromTemplate ? kTemplateModel : _model,
      ...(r ?? playerTemplateStory(p, seed: seed)).toJson(),
      'prompt_version': fromTemplate
          ? kTemplatePromptVersion
          : kOnDevicePromptVersion,
      'generated_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'age_band': p.ageBand,
      'games_included_count': 5,
      'below_threshold': false,
    };
  }

  /// Generate, check, and retry once with the problems listed. Null on any
  /// failure: model unavailable, an error or timeout, or a second reply that
  /// still fails the check.
  Future<T?> _checked<T>({
    required String system,
    required String prompt,
    required String shape,
    required T Function(String raw) parse,
    required List<String> Function(T result) check,
  }) async {
    try {
      if (!await isAvailable()) return null;
    } catch (_) {
      return null;
    }

    Future<(T?, List<String>)> attempt(String p) async {
      try {
        final raw = await generate(
          system: system,
          prompt: p,
          shape: shape,
        ).timeout(timeout);
        final result = parse(raw);
        return (result, check(result));
      } on FormatException {
        return (null, const ['Reply with only the JSON object asked for.']);
      }
    }

    try {
      final (first, problems) = await attempt(prompt);
      if (first != null && problems.isEmpty) return first;
      final (second, again) = await attempt(retryPrompt(prompt, problems));
      return (second != null && again.isEmpty) ? second : null;
    } catch (_) {
      // A platform error or timeout: nothing to retry with.
      return null;
    }
  }
}
