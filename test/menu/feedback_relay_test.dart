// LF17 PR 2: feedback goes to the relay in local-first builds.
//
// The relay (workers/feedback-relay) rejects anything outside its shape, so
// the body built here is held to the same rules its parseFeedback enforces.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:courtside_i_q/features/menu/feedback_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/package_info'),
            (call) async => {
                  'appName': 'Courtside IQ',
                  'packageName': 'com.mycompany.courtsideiq',
                  'version': '2.2.0',
                  'buildNumber': '400',
                  'buildSignature': '',
                });
  });

  test('body matches the relay shape and carries nothing personal', () {
    final b = feedbackRelayBody(
      category: FeedbackCategory.bug,
      message: '  The list did not refresh.  ',
      appVersion: '2.2.0 (400)',
      platform: 'iOS',
      installId: 'a1b2c3d4-0000-4000-8000-000000000000',
    );
    expect(b.keys.toSet(),
        {'category', 'message', 'appVersion', 'platform', 'installId'});
    expect(b['category'], 'Bug');
    expect(b['message'], 'The list did not refresh.');
    expect(RegExp(r'^[A-Za-z0-9-]{8,64}$').hasMatch(b['installId']!), isTrue);
  });

  test('install id is made once and kept', () async {
    final a = await feedbackInstallId();
    final b = await feedbackInstallId();
    expect(a, b);
    expect(RegExp(r'^[A-Za-z0-9-]{8,64}$').hasMatch(a), isTrue);
  });

  test('posts to the relay and succeeds on 202', () async {
    Uri? sentTo;
    Map<String, dynamic>? sent;
    final repo = FeedbackRepository(
      useRelay: true,
      poster: (url, body) async {
        sentTo = url;
        sent = jsonDecode(body) as Map<String, dynamic>;
        return 202;
      },
    );
    final ok = await repo.send(
        category: FeedbackCategory.idea, message: 'Add shot charts');
    expect(ok, isTrue);
    expect(sentTo, kFeedbackRelayUrl);
    expect(sent!['category'], 'Idea');
    expect(sent!['appVersion'], '2.2.0 (400)');
  });

  test('a refused or failed post reports false so the form keeps the text',
      () async {
    for (final status in [429, 400, 502]) {
      final repo = FeedbackRepository(
          useRelay: true, poster: (_, __) async => status);
      expect(
          await repo.send(category: FeedbackCategory.other, message: 'hi'),
          isFalse,
          reason: 'status $status');
    }
    final throwing = FeedbackRepository(
        useRelay: true, poster: (_, __) async => throw Exception('offline'));
    expect(
        await throwing.send(category: FeedbackCategory.other, message: 'hi'),
        isFalse);
  });
}
