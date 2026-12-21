// The app's on-device insight engine - local-first LF13, Fuller insights PR 1.
//
// Three writers, picked fresh for every insight
// (lib/courtside_iq/insights/fuller_insights.dart):
//   1. Apple's model, on iPhones that have it. It passed the LF5 bake-off.
//   2. The downloaded model (Fuller insights), for a Premium parent who has
//      it switched on. Gemini Nano on Android is still untested, so on
//      Android this is the only model there is.
//   3. Neither: the engine writes the LF14 template insight.

import 'dart:io' show Platform;

import '/courtside_iq/insights/fuller_insights.dart';
import '/courtside_iq/insights/ondevice_insight_engine.dart';
import 'fuller_insights_service.dart';
import 'ondevice_ai.dart';

const _ai = OnDeviceAi();

// Set by isAvailable, which the engine always asks before it generates, then
// read by generate and by modelNow for that same insight.
InsightWriter _writer = InsightWriter.template;

Future<bool> _pickWriter() async {
  // Asked every time: Apple Intelligence can be off, or its model still
  // downloading, and the parent can add or remove the downloaded model
  // between games.
  final builtIn = Platform.isIOS && (await _ai.status()).available;
  _writer = await FullerInsightsService.instance.chooseWriter(
    builtInAvailable: builtIn,
  );
  return _writer != InsightWriter.template;
}

final OnDeviceInsightEngine appInsightEngine = OnDeviceInsightEngine(
  isAvailable: _pickWriter,
  modelNow: () => _writer == InsightWriter.fuller
      ? kFullerInsightsModel
      : kAppleFoundationModel,
  generate: ({required system, required prompt, required shape}) {
    final s = OnDeviceAiShape.values.byName(shape);
    return _writer == InsightWriter.fuller
        ? appGemmaWriter.generate(system: system, prompt: prompt, shape: s)
        : _ai.generate(system: system, prompt: prompt, shape: s);
  },
);
