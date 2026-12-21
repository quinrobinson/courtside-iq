// The downloaded model (Gemma 4 E2B) writing on the phone through llama.cpp.
// Fuller insights, PR 1. Rules: lib/courtside_iq/insights/fuller_insights.dart.
//
// This file only RUNS a model file that is already on the phone. Downloading
// it is fuller_insights_service.dart's job, so nothing here touches the
// network.
//
// The model is about 3 GB in memory. It is loaded on the first insight and
// let go again after a short quiet spell, so it is not held while the parent
// is just browsing.

import 'dart:async';
import 'dart:convert';

import 'package:llamadart/llamadart.dart';

import 'ondevice_ai.dart';

/// How long the model stays loaded after the last insight. Saving a game
/// writes the game insight and then the player story, seconds apart; this
/// covers that pair without holding the memory for long.
const Duration kGemmaIdleUnload = Duration(seconds: 45);

// The reply shapes the iPhone asks Apple's model for (GameInsightOdOut and
// PlayerInsightOdOut in ios/Runner/AppDelegate.swift), as JSON schemas.
const Map<String, dynamic> _gameSchema = {
  'type': 'object',
  'properties': {
    'text': {
      'type': 'string',
      'description':
          "2 to 3 sentences for the parent, using the player's first name and no pronouns",
    },
  },
  'required': ['text'],
};
const Map<String, dynamic> _playerSchema = {
  'type': 'object',
  'properties': {
    'whats_working': {
      'type': 'string',
      'description': '1 to 2 sentences, at most 35 words, on the main strength',
    },
    'needs_development': {
      'type': 'string',
      'description':
          '1 to 2 sentences, at most 35 words, on the area to grow, framed as the next layer',
    },
    'growth_edge': {
      'type': 'string',
      'description':
          'One sentence, at most 18 words, naming an in-game moment to watch for',
    },
  },
  'required': ['whats_working', 'needs_development', 'growth_edge'],
};

class GemmaWriter {
  GemmaWriter({required this.modelPath, this.idleUnload = kGemmaIdleUnload});

  /// Where the model file is right now, or null when it is not on the phone.
  /// Asked on every load: the parent can remove the model at any time.
  final String? Function() modelPath;
  final Duration idleUnload;

  LlamaEngine? _engine;
  String? _loadedPath;
  Future<LlamaEngine>? _loading;
  Timer? _idle;

  Future<LlamaEngine> _load() {
    final path = modelPath();
    if (path == null) {
      throw StateError('The model is not on this phone.');
    }
    final existing = _engine;
    if (existing != null && _loadedPath == path) {
      return Future.value(existing);
    }
    // One load at a time: two insights asked for together share it.
    return _loading ??= () async {
      try {
        await unload();
        final engine = await LlamaEngine.load(
          LlamaModel(ModelSource.path(path)),
        );
        _engine = engine;
        _loadedPath = path;
        return engine;
      } finally {
        _loading = null;
      }
    }();
  }

  /// Runs one prompt and returns the model's reply, which is the JSON object
  /// the prompt asks for. Throws when the model is missing or the reply is
  /// cut short; the engine turns any throw into a template insight.
  Future<String> generate({
    required String system,
    required String prompt,
    required OnDeviceAiShape shape,
  }) async {
    _idle?.cancel();
    try {
      final engine = await _load();
      final story = shape == OnDeviceAiShape.playerOd;
      final reply = await engine
          .create(
            [
              LlamaChatMessage.fromText(
                role: LlamaChatRole.system,
                text: system,
              ),
              LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
            ],
            // Answer directly, as the tested runs did.
            enableThinking: false,
            responseFormat: {
              'type': 'json_schema',
              'json_schema': {
                'name': story ? 'player_story' : 'game_note',
                'schema': story ? _playerSchema : _gameSchema,
              },
            },
            params: const GenerationParams(maxTokens: 320),
          )
          .text();
      // Fail here rather than in the parser if the JSON is cut short.
      jsonDecode(reply);
      return reply;
    } finally {
      _idle = Timer(idleUnload, unload);
    }
  }

  /// Lets the model go. Safe to call when nothing is loaded. Called before the
  /// model file is deleted.
  Future<void> unload() async {
    _idle?.cancel();
    _idle = null;
    final engine = _engine;
    _engine = null;
    _loadedPath = null;
    await engine?.dispose();
  }
}
