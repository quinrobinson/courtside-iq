// Sending feedback — Phase 4.15c, relay added in LF17 PR 2
//
// TWO DESTINATIONS, CHOSEN BY THE BUILD.
// - Local-first builds (LOCAL_FIRST=true) post to the feedback relay, a small
//   Cloudflare Worker (workers/feedback-relay) that opens an issue in the
//   private repo quinrobinson/courtside-iq-feedback. No account exists in a
//   local-first app, so the relay is the only place a note can go once
//   Supabase is retired. The phone sends only what the parent wrote, the
//   category, the app version, the platform and a random id made on this
//   phone (so the relay can limit how often one phone sends). No name, no
//   email, no device id.
// - Every other build keeps the original path: one insert into
//   `public.feedback`, which is INSERT-ONLY for authenticated and anon roles.
//   That is the live 2.x app, and nothing about it changes here.
//
// THE CATEGORY GOES IN THE `rating` COLUMN on the Supabase path. v1's
// feedback screen asked for a rating and stored Solid / Good / Elite there;
// 508:1972 replaces that with Bug / Idea / Question / Other. Reusing the
// column avoided a migration for a rename.
//
// THE EMAIL IS TAKEN FROM THE SESSION on the Supabase path, not asked for.

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/backend/local/local_first_flag.dart';
import '/backend/supabase/supabase.dart';

/// What kind of note this is (508:1972).
enum FeedbackCategory { bug, idea, question, other }

extension FeedbackCategoryLabel on FeedbackCategory {
  String get label => switch (this) {
        FeedbackCategory.bug => 'Bug',
        FeedbackCategory.idea => 'Idea',
        FeedbackCategory.question => 'Question',
        FeedbackCategory.other => 'Other',
      };
}

/// The relay's address. Public on purpose: it holds no secret. The GitHub
/// key lives only in the Worker, and the Worker rate-limits each phone.
final Uri kFeedbackRelayUrl = Uri.parse(
    'https://courtside-iq-feedback-relay.quinrobinson.workers.dev/feedback');

/// The SharedPreferences key for this phone's random feedback id.
const String kFeedbackInstallIdKey = 'ciq_feedback_install_id';

/// Posts a JSON body and returns the HTTP status. Swapped out in tests.
typedef FeedbackPoster = Future<int> Function(Uri url, String jsonBody);

Future<int> _httpPost(Uri url, String jsonBody) async {
  final res = await http
      .post(url,
          headers: const {'content-type': 'application/json'}, body: jsonBody)
      .timeout(const Duration(seconds: 15));
  return res.statusCode;
}

/// The JSON the relay expects. Kept separate so a test can hold the shape to
/// the Worker's `parseFeedback` without any network.
Map<String, String> feedbackRelayBody({
  required FeedbackCategory category,
  required String message,
  required String appVersion,
  required String platform,
  required String installId,
}) =>
    {
      'category': category.label,
      'message': message.trim(),
      'appVersion': appVersion,
      'platform': platform,
      'installId': installId,
    };

/// This phone's random feedback id, made once and kept. It is not tied to the
/// parent, the device or any account; it only lets the relay count notes.
Future<String> feedbackInstallId() async {
  final prefs = await SharedPreferences.getInstance();
  final existing = prefs.getString(kFeedbackInstallIdKey);
  if (existing != null && existing.isNotEmpty) return existing;
  final id = const Uuid().v4();
  await prefs.setString(kFeedbackInstallIdKey, id);
  return id;
}

class FeedbackRepository {
  const FeedbackRepository({this.useRelay, this.poster});

  /// Null means "decide by the build" (local-first builds use the relay).
  final bool? useRelay;

  /// Null means real HTTP.
  final FeedbackPoster? poster;

  /// Returns false if it could not be sent, so the screen can keep the
  /// message rather than swallowing something a parent took time to write.
  Future<bool> send({
    required FeedbackCategory category,
    required String message,
  }) async {
    try {
      if (useRelay ?? kLocalFirstBuild) {
        final info = await PackageInfo.fromPlatform();
        final body = feedbackRelayBody(
          category: category,
          message: message,
          appVersion: '${info.version} (${info.buildNumber})',
          platform: Platform.isIOS
              ? 'iOS'
              : Platform.isAndroid
                  ? 'Android'
                  : Platform.operatingSystem,
          installId: await feedbackInstallId(),
        );
        final status = await (poster ?? _httpPost)(
            kFeedbackRelayUrl, jsonEncode(body));
        return status >= 200 && status < 300;
      }
      await SupaFlow.client.from('feedback').insert({
        'rating': category.label,
        'feedback': message.trim(),
        'email': currentUserEmail,
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
