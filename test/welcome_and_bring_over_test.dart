// LF17 PR 2: the way in without an account.
//
// Welcome (1389:6431) and the Bring over version of the sign-in screen
// (1389:6491). What matters: the approved words are there, "Get started" and
// "Start fresh instead" settle the phone before going home (in that order, or
// the router would bounce the parent back out), and the footer opens the one
// sign-in screen that is left. The OAuth buttons are not tapped: they call the
// real auth manager.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:courtside_i_q/features/auth/auth_landing_page.dart';
import 'package:courtside_i_q/features/onboarding/welcome_page.dart';
import 'package:courtside_i_q/index.dart';

GoRouter _router(Widget start, List<String> log) => GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(path: '/start', builder: (_, __) => start),
        GoRoute(
            name: HomeWidget.routeName,
            path: HomeWidget.routePath,
            builder: (_, __) {
              log.add('home');
              return const Text('HOME');
            }),
        GoRoute(
            name: UserAuthWidget.routeName,
            path: UserAuthWidget.routePath,
            builder: (_, __) => const Text('SIGN IN')),
        GoRoute(
            name: OnBoardWidget.routeName,
            path: OnBoardWidget.routePath,
            builder: (_, __) => const Text('ONBOARD')),
        GoRoute(
            name: WelcomeWidget.routeName,
            path: WelcomeWidget.routePath,
            builder: (_, __) => const Text('WELCOME')),
      ],
    );

Future<void> _pump(WidgetTester tester, Widget start, List<String> log) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
      MaterialApp.router(routerConfig: _router(start, log)));
  await tester.pumpAndSettle();
}

void main() {
  group('Welcome', () {
    testWidgets('shows the approved words', (tester) async {
      await _pump(tester, const WelcomePage(), []);
      expect(find.text('Ready for tip-off'), findsOneWidget);
      expect(
          find.text('Track your player’s development, game by game. '
              'Everything stays on this phone, no account needed.'),
          findsOneWidget);
      expect(find.text('Get started'), findsOneWidget);
      expect(
          find.bySemanticsLabel(
              'Used Courtside IQ before? Bring over your games'),
          findsOneWidget);
    });

    testWidgets('Get started settles the phone, then goes home',
        (tester) async {
      final log = <String>[];
      await _pump(
          tester,
          WelcomePage(onStartFresh: () async => log.add('settled')),
          log);
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(log, ['settled', 'home']);
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('the footer opens the sign-in screen', (tester) async {
      await _pump(tester, const WelcomePage(), []);
      await tester.tap(find.bySemanticsLabel(
          'Used Courtside IQ before? Bring over your games'));
      await tester.pumpAndSettle();
      expect(find.text('SIGN IN'), findsOneWidget);
    });
  });

  group('Bring over', () {
    testWidgets('uses the approved words and drops the legal line',
        (tester) async {
      await _pump(
          tester,
          const AuthLandingPage(bringOver: true, isAndroidOverride: false),
          []);
      expect(find.text('Bring over your games'), findsOneWidget);
      expect(
          find.text('Sign in one last time to copy your players and games '
              'onto this phone. After that, everything lives here and you '
              'won’t need an account.'),
          findsOneWidget);
      expect(find.text('Start fresh instead'), findsOneWidget);
      expect(find.text('Get started'), findsNothing);
      expect(find.textContaining('Terms of Service'), findsNothing);
      for (final b in [
        'Continue with Apple',
        'Continue with Google',
        'Continue with Email',
      ]) {
        expect(find.text(b), findsOneWidget);
      }
    });

    testWidgets('Start fresh instead settles the phone, then goes home',
        (tester) async {
      final log = <String>[];
      await _pump(
          tester,
          AuthLandingPage(
              bringOver: true,
              isAndroidOverride: false,
              onStartFresh: () async => log.add('settled')),
          log);
      await tester.ensureVisible(find.text('Start fresh instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start fresh instead'));
      await tester.pumpAndSettle();
      expect(log, ['settled', 'home']);
    });

    testWidgets('the store build keeps the original sign-in screen',
        (tester) async {
      await _pump(
          tester,
          const AuthLandingPage(bringOver: false, isAndroidOverride: false),
          []);
      expect(find.text('Get started'), findsOneWidget);
      expect(find.text('Start fresh instead'), findsNothing);
      expect(find.textContaining('Terms of Service'), findsOneWidget);
    });
  });
}
