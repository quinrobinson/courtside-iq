import 'dart:async';
import 'dart:convert';

import 'package:courtside_i_q/backend/ondevice_ai/bakeoff_runner.dart';
import 'package:courtside_i_q/backend/ondevice_ai/ondevice_ai.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the phone's model: answers every prompt with a fixed reply.
class _FakeAi extends OnDeviceAi {
  _FakeAi({this.available = true});
  final bool available;
  final prompts = <String>[];

  @override
  Future<OnDeviceAiStatus> status() async => OnDeviceAiStatus(
    available,
    available ? 'available' : 'deviceNotEligible',
  );

  @override
  Future<String> generate({
    required String system,
    required String prompt,
    required OnDeviceAiShape shape,
  }) async {
    prompts.add(prompt);
    if (prompt.contains('Rae')) throw Exception('guardrail');
    return (shape == OnDeviceAiShape.game || shape == OnDeviceAiShape.gameOd)
        ? '```json\n{"text":"Jo was sharp — truly.","summary":"Sharp night",'
              '"highlight_metric":"none","tier_context":"none"}\n```'
        : '{"headline":"Jo Grows","whats_working":"a","needs_development":"b",'
              '"trend_direction":"stable","strength_focus":"scoring",'
              '"growth_edge":"c"}';
  }
}

const _cases = '''{"games":[
 {"id":"g01","name":"Jo","position":"Guard","age_band":"11U-13U",
  "stats":{"points":12,"fg_attempt":8,"ft_attempt":2,"assist":1,"turnover":1,
   "steal":2,"block":0,"off_reb":1,"def_reb":2},"claude":{}},
 {"id":"g02","name":"Rae","position":null,"age_band":null,
  "stats":{"points":4,"fg_attempt":6,"ft_attempt":0,"assist":0,"turnover":0,
   "steal":0,"block":0,"off_reb":0,"def_reb":0},"claude":{}}],
"players":[
 {"id":"p01","name":"Jo","position":"Guard","age_band":"11U-13U","total_games":9,
  "snapshot":{"rolling_ppsa":0.9,"trend_direction_ppsa":"stable"},"claude":{}}]}''';

Future<List<String>> _capture(Future<void> Function() body) async {
  final lines = <String>[];
  await runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => lines.add(line),
    ),
  );
  return lines;
}

Map<String, dynamic> _decode(List<String> lines, String id) {
  final parts = lines.where((l) => l.startsWith('[bakeoff] $id ')).toList();
  final b64 = parts.map((l) => l.split(' ').last).join();
  return jsonDecode(utf8.decode(base64.decode(b64))) as Map<String, dynamic>;
}

void main() {
  test('runs every case, cleans replies, and survives a failure', () async {
    final ai = _FakeAi();
    final lines = await _capture(
      () => runOnDeviceBakeoff(ai: ai, casesJson: _cases, promptVersion: 'v3'),
    );

    expect(ai.prompts, hasLength(3));
    final g1 = _decode(lines, 'g01');
    expect(g1['error'], isNull);
    final parsed = g1['parsed'] as Map<String, dynamic>;
    expect(parsed['text'], 'Jo was sharp, truly.');
    expect(parsed['tier_context'], isNull);
    expect(_decode(lines, 'g02')['error'], contains('guardrail'));
    expect(_decode(lines, 'p01')['parsed']['headline'], 'Jo Grows');
    expect(lines.last, '[bakeoff-info] DONE');
  });

  test('v4-od: labels come from code, not from the reply', () async {
    final ai = _FakeAi();
    final lines = await _capture(
      () =>
          runOnDeviceBakeoff(ai: ai, casesJson: _cases, promptVersion: 'v4-od'),
    );
    expect(ai.prompts.first, startsWith('Facts:'));
    final g1 = _decode(lines, 'g01')['parsed'] as Map<String, dynamic>;
    // 12 / (8 + 0.44 * 2) = 1.35: Elite for 11U-13U, whatever the reply says.
    expect(g1['highlight_metric'], 'ppsa');
    expect(g1['tier_context'], 'Elite');
    expect(_decode(lines, 'meta')['prompt'], 'v4-od');
    expect(_decode(lines, 'p01')['parsed']['trend_direction'], 'stable');
  });

  test('stops cleanly when the phone cannot run the model', () async {
    final ai = _FakeAi(available: false);
    final lines = await _capture(
      () => runOnDeviceBakeoff(ai: ai, casesJson: _cases),
    );
    expect(ai.prompts, isEmpty);
    expect(lines.any((l) => l.contains('not available')), isTrue);
  });

  test('does nothing without installed cases', () async {
    final ai = _FakeAi();
    final lines = await _capture(
      () => runOnDeviceBakeoff(ai: ai, casesJson: ''),
    );
    expect(ai.prompts, isEmpty);
    expect(lines.single, contains('No cases installed'));
  });
}
