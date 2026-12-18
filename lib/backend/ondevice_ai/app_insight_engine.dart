// The app's on-device insight engine - local-first LF13.
//
// iPhone only, for now: Apple's model passed the LF5 bake-off; Gemini Nano on
// Android is untested (no supported phone on hand), so Android phones report
// "unavailable" here and get no on-device note until it is tested.

import 'dart:io' show Platform;

import '/courtside_iq/insights/ondevice_insight_engine.dart';
import 'ondevice_ai.dart';

const _ai = OnDeviceAi();

final OnDeviceInsightEngine appInsightEngine = OnDeviceInsightEngine(
  // Asked every time: Apple Intelligence can be off, or the model still
  // downloading, and that can change between games.
  isAvailable: () async => Platform.isIOS && (await _ai.status()).available,
  generate: ({required system, required prompt, required shape}) =>
      _ai.generate(
        system: system,
        prompt: prompt,
        shape: OnDeviceAiShape.values.byName(shape),
      ),
);
