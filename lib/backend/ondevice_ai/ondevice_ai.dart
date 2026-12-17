// Thin wrapper over the native on-device model bridge (local-first plan, LF4).
//
// iOS: Apple Foundation Models, in ios/Runner/AppDelegate.swift.
// Android: ML Kit Prompt API (Gemini Nano), in
//   android/app/src/debug/kotlin/com/mycompany/courtsideiq/OnDeviceAi.kt.
//   Debug builds only for now; release builds register no channel, which
//   reads here as "unavailable".

import 'package:flutter/services.dart';

const _channel = MethodChannel('courtside_iq/ondevice_ai');

class OnDeviceAiStatus {
  const OnDeviceAiStatus(this.available, this.reason);
  final bool available;

  /// Why not, in the platform's own words (e.g. deviceNotEligible,
  /// appleIntelligenceNotEnabled, modelNotReady, downloadable).
  final String reason;

  @override
  String toString() => available ? 'available' : 'unavailable ($reason)';
}

/// The reply shape to ask for. game/player: the v3 shapes Claude returns.
/// gameOd/playerOd: the on-device v4-od shapes, where code owns the labels
/// and the model writes only the sentences.
enum OnDeviceAiShape { game, player, gameOd, playerOd }

class OnDeviceAi {
  const OnDeviceAi();

  Future<OnDeviceAiStatus> status() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('status');
      return OnDeviceAiStatus(
        m?['available'] == true,
        '${m?['reason'] ?? 'unknown'}',
      );
    } on MissingPluginException {
      return const OnDeviceAiStatus(false, 'no_bridge_in_this_build');
    } on PlatformException catch (e) {
      return OnDeviceAiStatus(false, 'error: ${e.message}');
    }
  }

  /// Android only: starts the Gemini Nano download when the phone supports it
  /// but has not fetched the model yet. Returns the outcome.
  Future<String> download() async =>
      await _channel.invokeMethod<String>('download') ?? 'unknown';

  /// Runs one prompt and returns the model's reply text, which should be the
  /// JSON object the prompt asks for. Throws [PlatformException] on failure.
  Future<String> generate({
    required String system,
    required String prompt,
    required OnDeviceAiShape shape,
  }) async =>
      await _channel.invokeMethod<String>('generate', {
        'system': system,
        'prompt': prompt,
        'shape': shape.name,
      }) ??
      '';
}
