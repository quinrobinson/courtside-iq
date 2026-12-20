// LF17 PR 5: the App lock gate (1393:6680 / 1430:2544).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:courtside_i_q/courtside_iq/design/ci_theme.dart';
import 'package:courtside_i_q/features/app_lock/app_lock_gate.dart';

class _Phone {
  _Phone({this.on = true, this.canLock = true, this.answer = true});
  bool on;
  bool canLock;
  bool answer;
  int prompts = 0;

  AppLockActions get actions => AppLockActions(
        isOn: () async => on,
        setOn: (v) async => on = v,
        canLock: () async => canLock,
        unlock: () async {
          prompts++;
          return answer;
        },
      );
}

Future<DateTime Function()> _pump(
  WidgetTester tester,
  _Phone phone, {
  bool isIos = true,
  List<DateTime>? now,
}) async {
  final clock = now ?? [DateTime(2026, 12, 19, 18)];
  DateTime read() => clock.first;
  await tester.pumpWidget(
    MaterialApp(
      theme: CiTheme.base(),
      builder: (context, child) => AppLockGate(
        actions: phone.actions,
        isIos: isIos,
        clock: read,
        child: child!,
      ),
      home: const Scaffold(body: Text('Today')),
    ),
  );
  await tester.pumpAndSettle();
  return read;
}

void _lifecycle(WidgetTester tester, AppLifecycleState s) =>
    tester.binding.handleAppLifecycleStateChanged(s);

void main() {
  testWidgets('off: the app opens straight in, no prompt', (tester) async {
    final phone = _Phone(on: false);
    await _pump(tester, phone);
    expect(find.text('Courtside IQ is locked'), findsNothing);
    expect(find.text('Today'), findsOneWidget);
    expect(phone.prompts, 0);
  });

  testWidgets('on: launch asks once and opens when it passes', (tester) async {
    final phone = _Phone();
    await _pump(tester, phone);
    expect(phone.prompts, 1);
    expect(find.text('Courtside IQ is locked'), findsNothing);
  });

  testWidgets('a failed check keeps the lock screen up', (tester) async {
    final phone = _Phone(answer: false);
    await _pump(tester, phone);
    expect(find.text('Courtside IQ is locked'), findsOneWidget);
    expect(find.text('Use Face ID to see your players and games.'),
        findsOneWidget);
    expect(find.text('Unlock with Face ID'), findsOneWidget);
    expect(find.text('Use passcode'), findsOneWidget);

    phone.answer = true;
    await tester.tap(find.text('Unlock with Face ID'));
    await tester.pumpAndSettle();
    expect(find.text('Courtside IQ is locked'), findsNothing);
    expect(phone.prompts, 2);
  });

  testWidgets('Android wording', (tester) async {
    final phone = _Phone(answer: false);
    await _pump(tester, phone, isIos: false);
    expect(find.text('Use your fingerprint to see your players and games.'),
        findsOneWidget);
    expect(find.text('Unlock with fingerprint'), findsOneWidget);
    expect(find.text('Use PIN'), findsOneWidget);
  });

  testWidgets('a phone with no passcode is never locked', (tester) async {
    final phone = _Phone(canLock: false, answer: false);
    await _pump(tester, phone);
    expect(find.text('Courtside IQ is locked'), findsNothing);
    expect(phone.prompts, 0);
  });

  testWidgets('back within a minute: no lock', (tester) async {
    final phone = _Phone();
    final now = [DateTime(2026, 12, 19, 18)];
    await _pump(tester, phone, now: now);
    _lifecycle(tester, AppLifecycleState.inactive);
    _lifecycle(tester, AppLifecycleState.hidden);
    _lifecycle(tester, AppLifecycleState.paused);
    now[0] = now[0].add(const Duration(seconds: 40));
    _lifecycle(tester, AppLifecycleState.hidden);
    _lifecycle(tester, AppLifecycleState.inactive);
    _lifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(phone.prompts, 1);
  });

  testWidgets('back after a minute: locks and asks again', (tester) async {
    final phone = _Phone(answer: true);
    final now = [DateTime(2026, 12, 19, 18)];
    await _pump(tester, phone, now: now);
    phone.answer = false;
    _lifecycle(tester, AppLifecycleState.inactive);
    _lifecycle(tester, AppLifecycleState.hidden);
    _lifecycle(tester, AppLifecycleState.paused);
    now[0] = now[0].add(const Duration(minutes: 2));
    _lifecycle(tester, AppLifecycleState.hidden);
    _lifecycle(tester, AppLifecycleState.inactive);
    _lifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(phone.prompts, 2);
    expect(find.text('Courtside IQ is locked'), findsOneWidget);
  });

  testWidgets('"inactive" alone for over a minute still locks',
      (tester) async {
    // iOS 26 reported only inactive -> resumed for a trip to the home screen.
    final phone = _Phone();
    final now = [DateTime(2026, 12, 19, 18)];
    await _pump(tester, phone, now: now);
    _lifecycle(tester, AppLifecycleState.inactive);
    now[0] = now[0].add(const Duration(minutes: 2));
    _lifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(phone.prompts, 2);
  });

  testWidgets('the gate\'s own Face ID sheet does not start the clock',
      (tester) async {
    // The sheet makes the app inactive while it is up; a slow unlock must
    // not count as time away and ask a second time.
    final now = [DateTime(2026, 12, 19, 18)];
    final done = Completer<bool>();
    var prompts = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: CiTheme.base(),
        builder: (context, child) => AppLockGate(
          actions: AppLockActions(
            isOn: () async => true,
            setOn: (_) async {},
            canLock: () async => true,
            unlock: () {
              prompts++;
              return done.future;
            },
          ),
          isIos: true,
          clock: () => now.first,
          child: child!,
        ),
        home: const Scaffold(body: Text('Today')),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(prompts, 1);
    _lifecycle(tester, AppLifecycleState.inactive);
    now[0] = now[0].add(const Duration(minutes: 2));
    _lifecycle(tester, AppLifecycleState.resumed);
    done.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Courtside IQ is locked'), findsNothing);
    expect(prompts, 1);
  });
}
