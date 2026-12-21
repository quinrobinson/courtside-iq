// Fuller insights (PR 1): the rules, and the download service against a fake
// phone. No network, no model.

import 'dart:async';

import 'package:courtside_i_q/backend/ondevice_ai/fuller_insights_service.dart';
import 'package:courtside_i_q/courtside_iq/insights/fuller_insights.dart';
import 'package:flutter_test/flutter_test.dart';

const gb = 1024 * 1024 * 1024;

class FakePhone implements FullerInsightsPlatform {
  final store = <String, String>{};
  final files = <String>{};
  bool wifi = true;
  int? memory = 8 * gb;
  bool? isPremium = true;
  int premiumReads = 0;
  int downloads = 0;
  int unloads = 0;

  /// Completed by the test to end the download: a path, or an error.
  Completer<String>? pending;
  void Function(double)? progress;

  @override
  Future<String?> read(String key) async => store[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? store.remove(key) : store[key] = value;
  @override
  Future<String> download(void Function(double fraction) onProgress) {
    downloads++;
    progress = onProgress;
    return (pending = Completer<String>()).future;
  }

  @override
  void cancelDownload() {
    final p = pending;
    if (p != null && !p.isCompleted) {
      p.completeError(const FullerInsightsDownloadCancelled());
    }
  }

  @override
  Future<void> deleteModel() async => files.clear();
  @override
  Future<bool> fileExists(String path) async => files.contains(path);
  @override
  Future<bool> onWifi() async => wifi;
  @override
  Future<int?> memoryBytes() async => memory;
  @override
  Future<bool?> premium() async {
    premiumReads++;
    return isPremium;
  }

  @override
  Future<void> unloadModel() async => unloads++;

  void finish() {
    files.add('/m/model.gguf');
    pending!.complete('/m/model.gguf');
  }
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('rules', () {
    test('the download is offered only with enough memory and no built-in '
        'model', () {
      bool offered(int? mem, bool builtIn) =>
          fullerInsightsOffered(memoryBytes: mem, builtInAvailable: builtIn);
      expect(offered(8 * gb, false), isTrue);
      // A phone sold as 6 GB reports a little under 6.
      expect(offered((5.6 * gb).round(), false), isTrue);
      // The Galaxy A15 that took ten minutes a note.
      expect(offered((3.6 * gb).round(), false), isFalse);
      expect(offered(8 * gb, true), isFalse);
      expect(offered(null, false), isFalse);
    });

    test('the Menu row stays while anything is on the phone', () {
      for (final s in FullerInsightsState.values) {
        expect(
          fullerInsightsRowVisible(offered: false, state: s),
          s != FullerInsightsState.off,
          reason: s.name,
        );
        expect(fullerInsightsRowVisible(offered: true, state: s), isTrue);
      }
    });

    test('writer order: built-in, then the download for Premium, then '
        'templates', () {
      InsightWriter pick(bool builtIn, bool premium, FullerInsightsState s) =>
          chooseInsightWriter(
            builtInAvailable: builtIn,
            premium: premium,
            state: s,
          );
      const on = FullerInsightsState.on;
      expect(pick(true, true, on), InsightWriter.builtIn);
      expect(pick(false, true, on), InsightWriter.fuller);
      expect(pick(false, false, on), InsightWriter.template);
      for (final s in FullerInsightsState.values.where((s) => s != on)) {
        expect(pick(false, true, s), InsightWriter.template, reason: s.name);
      }
    });

    test('reads total memory from /proc/meminfo', () {
      expect(
        parseMemTotalBytes('MemTotal:        3716244 kB\nMemFree: 1 kB\n'),
        3716244 * 1024,
      );
      expect(parseMemTotalBytes('nothing here'), isNull);
    });

    test('a download cut short carries on at launch only on Wi-Fi', () {
      FullerInsightsState launch(
        FullerInsightsState saved, {
        bool file = false,
        bool wifi = true,
      }) => stateOnLaunch(saved: saved, modelFilePresent: file, onWifi: wifi);
      const d = FullerInsightsState.downloading;
      expect(launch(d), d);
      expect(launch(d, wifi: false), FullerInsightsState.paused);
      expect(
        launch(FullerInsightsState.on, file: true),
        FullerInsightsState.on,
      );
      // The file went missing: back to Off, never On with nothing behind it.
      expect(launch(FullerInsightsState.on), FullerInsightsState.off);
      expect(launch(FullerInsightsState.paused), FullerInsightsState.paused);
      expect(launch(FullerInsightsState.off), FullerInsightsState.off);
    });

    test('the pinned file is a full commit and a full checksum', () {
      expect(kFullerInsightsRevision, matches(RegExp(r'^[0-9a-f]{40}$')));
      expect(kFullerInsightsSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('the developer switch is off', () {
      expect(kFullerInsightsDev, isFalse);
    });
  });

  group('service', () {
    test('starts Off and writes with templates', () async {
      final phone = FakePhone();
      final s = FullerInsightsService(phone, dev: false);
      await s.init();
      expect(s.state, FullerInsightsState.off);
      expect(s.modelPath, isNull);
      expect(
        await s.chooseWriter(builtInAvailable: false),
        InsightWriter.template,
      );
      // Nothing downloaded, so the store is not asked.
      expect(phone.premiumReads, 0);
      expect(phone.downloads, 0);
    });

    test('download: Downloading with progress, then On and saved', () async {
      final phone = FakePhone();
      final s = FullerInsightsService(phone, dev: false);
      await s.init();
      final states = <FullerInsightsState>[];
      s.addListener(() => states.add(s.state));
      final done = s.start();
      await settle();
      expect(s.state, FullerInsightsState.downloading);
      expect(phone.store['fuller_insights_state'], 'downloading');
      phone.progress!(0.42);
      expect(s.progress, 0.42);
      // The model is not usable until it has all arrived.
      expect(s.modelPath, isNull);
      expect(
        await s.chooseWriter(builtInAvailable: false),
        InsightWriter.template,
      );
      phone.finish();
      await done;
      expect(s.state, FullerInsightsState.on);
      expect(s.modelPath, '/m/model.gguf');
      expect(phone.store['fuller_insights_state'], 'on');
      expect(states.last, FullerInsightsState.on);
      expect(
        await s.chooseWriter(builtInAvailable: false),
        InsightWriter.fuller,
      );
      expect(
        await s.chooseWriter(builtInAvailable: true),
        InsightWriter.builtIn,
      );
    });

    test('a second start while downloading does not download twice', () async {
      final phone = FakePhone();
      final s = FullerInsightsService(phone, dev: false);
      await s.init();
      final a = s.start();
      final b = s.start();
      await settle();
      expect(phone.downloads, 1);
      phone.finish();
      await Future.wait([a, b]);
      await s.start();
      expect(phone.downloads, 1);
    });

    test('a failed download is Paused, and start picks it up again', () async {
      final phone = FakePhone();
      final s = FullerInsightsService(phone, dev: false);
      await s.init();
      final first = s.start();
      await settle();
      phone.progress!(0.8);
      phone.pending!.completeError(Exception('Failed host lookup'));
      await first;
      expect(s.state, FullerInsightsState.paused);
      expect(s.progress, 0.8);
      final second = s.start();
      await settle();
      expect(phone.downloads, 2);
      phone.finish();
      await second;
      expect(s.state, FullerInsightsState.on);
    });

    test('remove stops a download, unloads, deletes and goes Off', () async {
      final phone = FakePhone();
      final s = FullerInsightsService(phone, dev: false);
      await s.init();
      unawaited(s.start());
      await settle();
      await s.remove();
      expect(s.state, FullerInsightsState.off);
      expect(phone.unloads, 1);
      expect(phone.store['fuller_insights_state'], 'off');

      unawaited(s.start());
      await settle();
      phone.finish();
      await settle();
      expect(s.state, FullerInsightsState.on);
      await s.remove();
      expect(s.state, FullerInsightsState.off);
      expect(s.modelPath, isNull);
      expect(phone.files, isEmpty);
      expect(phone.store.containsKey('fuller_insights_path'), isFalse);
      expect(
        await s.chooseWriter(builtInAvailable: false),
        InsightWriter.template,
      );
    });

    test('a new launch restores On when the file is still there', () async {
      final phone = FakePhone()
        ..store['fuller_insights_state'] = 'on'
        ..store['fuller_insights_path'] = '/m/model.gguf'
        ..files.add('/m/model.gguf');
      final s = FullerInsightsService(phone, dev: false);
      await s.init();
      expect(s.state, FullerInsightsState.on);
      expect(s.modelPath, '/m/model.gguf');
      expect(phone.downloads, 0);
    });

    test('a new launch goes Off when the file has gone', () async {
      final phone = FakePhone()
        ..store['fuller_insights_state'] = 'on'
        ..store['fuller_insights_path'] = '/m/model.gguf';
      final s = FullerInsightsService(phone, dev: false);
      await s.init();
      expect(s.state, FullerInsightsState.off);
      expect(phone.downloads, 0);
    });

    test('a download cut short resumes at launch on Wi-Fi, waits on mobile '
        'data', () async {
      final onWifi = FakePhone()
        ..store['fuller_insights_state'] = 'downloading';
      final a = FullerInsightsService(onWifi, dev: false);
      await a.init();
      await settle();
      expect(a.state, FullerInsightsState.downloading);
      expect(onWifi.downloads, 1);

      final onData = FakePhone()
        ..store['fuller_insights_state'] = 'downloading'
        ..wifi = false;
      final b = FullerInsightsService(onData, dev: false);
      await b.init();
      await settle();
      expect(b.state, FullerInsightsState.paused);
      expect(onData.downloads, 0);
    });

    test('Premium: a parent who is not Premium gets templates', () async {
      final phone = FakePhone()
        ..store['fuller_insights_state'] = 'on'
        ..store['fuller_insights_path'] = '/m/model.gguf'
        ..files.add('/m/model.gguf')
        ..isPremium = false;
      final s = FullerInsightsService(phone, dev: false);
      expect(
        await s.chooseWriter(builtInAvailable: false),
        InsightWriter.template,
      );
    });

    test('Premium: with no signal the last answer stands', () async {
      final phone = FakePhone()
        ..store['fuller_insights_state'] = 'on'
        ..store['fuller_insights_path'] = '/m/model.gguf'
        ..files.add('/m/model.gguf');
      final s = FullerInsightsService(phone, dev: false);
      expect(
        await s.chooseWriter(builtInAvailable: false),
        InsightWriter.fuller,
      );
      phone.isPremium = null; // the store can't be reached
      expect(
        await s.chooseWriter(builtInAvailable: false),
        InsightWriter.fuller,
      );
      // And a phone that has never had an answer is not treated as Premium.
      final fresh = FakePhone()
        ..store['fuller_insights_state'] = 'on'
        ..store['fuller_insights_path'] = '/m/model.gguf'
        ..files.add('/m/model.gguf')
        ..isPremium = null;
      expect(
        await FullerInsightsService(
          fresh,
          dev: false,
        ).chooseWriter(builtInAvailable: false),
        InsightWriter.template,
      );
    });

    test('offered follows the phone memory', () async {
      final phone = FakePhone();
      final s = FullerInsightsService(phone, dev: false);
      expect(await s.offered(builtInAvailable: false), isTrue);
      expect(await s.offered(builtInAvailable: true), isFalse);
      phone.memory = (3.6 * gb).round();
      expect(await s.offered(builtInAvailable: false), isFalse);
    });
  });
}
