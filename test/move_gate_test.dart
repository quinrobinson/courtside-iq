// Move gate - local-first LF17 (PR 1)
//
// The gate's job is to keep a returning parent's app off an empty phone: the
// app shows only once the move is done, or once the parent chose to try later
// (which keeps them on the server). The policy is injected so these run with
// no Supabase and no phone database.

import 'dart:async';

import 'package:courtside_i_q/backend/local/phone_move.dart';
import 'package:courtside_i_q/courtside_iq/local_store/move_to_phone.dart';
import 'package:courtside_i_q/features/move/move_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePolicy implements MovePolicy {
  _FakePolicy({required this.owed, List<Object?>? outcomes})
    : _outcomes = outcomes ?? [];

  @override
  final bool owed;

  /// One per run: a MoveResult, or anything else to fail with.
  final List<Object?> _outcomes;
  int runs = 0;
  int laters = 0;
  Completer<void>? hold;

  @override
  Future<MoveResult> run({
    void Function(double fraction)? onProgress,
    void Function(int players, int games)? onCounts,
  }) async {
    final outcome = _outcomes[runs++];
    onProgress?.call(0.3);
    if (outcome is MoveResult) onCounts?.call(outcome.players, outcome.games);
    if (hold != null) await hold!.future;
    if (outcome is MoveResult) return outcome;
    throw const MoveFailed('network blip');
  }

  @override
  void later() => laters++;
}

const _moved = MoveResult({'players': 3, 'games': 42});

Future<void> _pump(WidgetTester tester, MovePolicy policy) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: MoveGate(policy: policy, child: const Text('TODAY')),
    ),
  );
}

void main() {
  testWidgets('a phone that owes nothing shows the app on the first frame', (
    tester,
  ) async {
    final policy = _FakePolicy(owed: false);
    await _pump(tester, policy);
    expect(find.text('TODAY'), findsOneWidget);
    expect(policy.runs, 0);
  });

  testWidgets('a returning parent sees Copying with their counts, never the '
      'app underneath', (tester) async {
    final policy = _FakePolicy(owed: true, outcomes: [_moved])
      ..hold = Completer<void>();
    await _pump(tester, policy);
    await tester.pump();

    expect(find.text('ALMOST THERE'), findsOneWidget);
    expect(find.text('Copying your games'), findsOneWidget);
    expect(
      find.text(
        '3 players and 42 games. '
        'Keep the app open, this only takes a few seconds.',
      ),
      findsOneWidget,
    );
    expect(find.text('TODAY'), findsNothing);

    policy.hold!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a finished move says what came over, then goes to Today', (
    tester,
  ) async {
    final policy = _FakePolicy(owed: true, outcomes: [_moved]);
    await _pump(tester, policy);
    await tester.pumpAndSettle();

    expect(find.text('ALL SET'), findsOneWidget);
    expect(find.text('Your games are here'), findsOneWidget);
    expect(
      find.text(
        '3 players and 42 games are on this phone now. '
        'You won’t need to sign in again.',
      ),
      findsOneWidget,
    );
    expect(find.text('TODAY'), findsNothing);

    await tester.tap(find.text('Go to Today'));
    await tester.pumpAndSettle();
    expect(find.text('TODAY'), findsOneWidget);
  });

  testWidgets('one player and one game read in the singular', (tester) async {
    final policy = _FakePolicy(
      owed: true,
      outcomes: [
        const MoveResult({'players': 1, 'games': 1}),
      ],
    );
    await _pump(tester, policy);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('1 player and 1 game are on this phone'),
      findsOneWidget,
    );
  });

  testWidgets('an account with no games does not say "0 players"', (
    tester,
  ) async {
    final policy = _FakePolicy(
      owed: true,
      outcomes: [
        const MoveResult({'players': 0, 'games': 0}),
      ],
    );
    await _pump(tester, policy);
    await tester.pumpAndSettle();
    expect(find.textContaining('0 players'), findsNothing);
    expect(
      find.textContaining('Everything is on this phone now.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed move says nothing was lost, and Try again retries', (
    tester,
  ) async {
    final policy = _FakePolicy(owed: true, outcomes: ['fail', _moved]);
    await _pump(tester, policy);
    await tester.pumpAndSettle();

    expect(find.text('NOT YET'), findsOneWidget);
    expect(find.text('We couldn’t finish'), findsOneWidget);
    expect(find.textContaining('Nothing was lost.'), findsOneWidget);
    expect(find.text('TODAY'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(policy.runs, 2);
    expect(find.text('Your games are here'), findsOneWidget);
  });

  testWidgets('Try later keeps the parent on the server and opens the app', (
    tester,
  ) async {
    final policy = _FakePolicy(owed: true, outcomes: ['fail']);
    await _pump(tester, policy);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Try later'));
    await tester.pumpAndSettle();
    expect(policy.laters, 1);
    expect(find.text('TODAY'), findsOneWidget);
  });

  testWidgets('back does not abandon a copy in progress', (tester) async {
    final policy = _FakePolicy(owed: true, outcomes: [_moved])
      ..hold = Completer<void>();
    await _pump(tester, policy);
    await tester.pump();

    final popScope = tester.widget<PopScope>(find.byType(PopScope));
    expect(popScope.canPop, isFalse);

    policy.hold!.complete();
    await tester.pumpAndSettle();
  });
}
