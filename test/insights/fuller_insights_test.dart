// Fuller insights (PR 1): the rules, and the download service against a fake
// phone. No network, no model.

import 'dart:async';

import 'package:courtside_i_q/backend/ondevice_ai/fuller_insights_service.dart';
import 'package:courtside_i_q/courtside_iq/insights/fuller_insights.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_phone.dart';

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

  group('Menu row (PR 2)', () {
    const off = FullerInsightsState.off;
    test('a Free parent with nothing downloaded sees Premium and the paywall',
        () {
      expect(
          fullerInsightsRowValue(premium: false, state: off, progress: 0),
          'Premium');
      expect(fullerInsightsRowAction(premium: false, state: off),
          FullerInsightsRowAction.paywall);
    });
    test('a Premium parent sees each state, with the percent floored', () {
      String v(FullerInsightsState s, [double p = 0]) =>
          fullerInsightsRowValue(premium: true, state: s, progress: p);
      expect(v(off), 'Off');
      expect(v(FullerInsightsState.downloading, 0.429), 'Downloading 42%');
      expect(v(FullerInsightsState.paused), 'Paused');
      expect(v(FullerInsightsState.on), 'On');
    });
    test('a lapsed parent can still see and remove what is on the phone', () {
      expect(
          fullerInsightsRowValue(
              premium: false, state: FullerInsightsState.on, progress: 1),
          'On');
      expect(
          fullerInsightsRowAction(
              premium: false, state: FullerInsightsState.on),
          FullerInsightsRowAction.remove);
    });
    test('taps: Off offers, Paused resumes, Downloading does nothing', () {
      FullerInsightsRowAction a(FullerInsightsState s) =>
          fullerInsightsRowAction(premium: true, state: s);
      expect(a(off), FullerInsightsRowAction.offerDownload);
      expect(a(FullerInsightsState.paused), FullerInsightsRowAction.resume);
      expect(a(FullerInsightsState.downloading), FullerInsightsRowAction.none);
    });
  });

  group('End-of-download notices (PR 2)', () {
    test('only a finished or failed download speaks', () {
      const d = FullerInsightsState.downloading;
      expect(fullerInsightsNotice(from: d, to: FullerInsightsState.on),
          FullerInsightsNotice.ready);
      expect(fullerInsightsNotice(from: d, to: FullerInsightsState.paused),
          FullerInsightsNotice.couldNotFinish);
      expect(fullerInsightsNotice(from: d, to: FullerInsightsState.off),
          isNull);
      expect(
          fullerInsightsNotice(
              from: FullerInsightsState.off, to: FullerInsightsState.on),
          isNull);
    });
  });
}
