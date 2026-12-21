import 'package:flutter/material.dart';
// These test the server app (2.1). Local-first is the default build since
// 2.2.0, so each screen here is pinned to the server app explicitly.
import 'package:flutter_test/flutter_test.dart';

import 'package:courtside_i_q/courtside_iq/design/components/ci_button.dart';
import 'package:courtside_i_q/courtside_iq/design/components/ci_logo_mark.dart';
import 'package:courtside_i_q/courtside_iq/design/components/dot_burst.dart';
import 'package:courtside_i_q/courtside_iq/design/tokens/ci_colors.dart';
import 'package:courtside_i_q/features/auth/auth_landing_page.dart';

// Nothing here taps a sign-in button: those call the real authManager against
// Supabase. What is testable without a device is which controls EXIST, which
// is exactly where the platform bug would live.

Future<void> _pump(WidgetTester tester, {bool? isAndroid}) =>
    tester.pumpWidget(MaterialApp(
      home: AuthLandingPage(isAndroidOverride: isAndroid, bringOver: false),
    ));

Finder _button(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(CiButton),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('platform', () {
    testWidgets('Apple is absent on Android, not merely disabled',
        (tester) async {
      // v1 renders an empty Container in its place. Apple sign-in on Android
      // is a dead end, and a DISABLED button still says "this exists for you"
      // to someone who can never use it.
      await _pump(tester, isAndroid: true);
      expect(_button('Continue with Apple'), findsNothing);
      expect(find.text('Continue with Apple'), findsNothing);
    });

    testWidgets('Apple is present on iOS', (tester) async {
      await _pump(tester, isAndroid: false);
      expect(_button('Continue with Apple'), findsOneWidget);
    });

    testWidgets('Google and Email are on both platforms', (tester) async {
      for (final android in [true, false]) {
        await _pump(tester, isAndroid: android);
        expect(_button('Continue with Google'), findsOneWidget,
            reason: 'isAndroid=$android');
        expect(_button('Continue with Email'), findsOneWidget,
            reason: 'isAndroid=$android');
      }
    });
  });

  group('composition', () {
    testWidgets('every action button spans the width', (tester) async {
      // These read as a stack of equal choices. A hugging button would break
      // the column and make one option look secondary.
      await _pump(tester, isAndroid: false);
      final width = tester.getSize(find.byType(AuthLandingPage)).width;
      for (final label in [
        'Continue with Apple',
        'Continue with Google',
        'Continue with Email',
      ]) {
        final w = tester.getSize(_button(label)).width;
        expect(w, greaterThan(width - 80), reason: '$label was $w');
      }
    });

    testWidgets('Email is the lime CTA; OAuth buttons are not', (tester) async {
      await _pump(tester, isAndroid: false);
      CiButtonStyle styleOf(String label) =>
          tester.widget<CiButton>(_button(label)).style;

      expect(styleOf('Continue with Email'), CiButtonStyle.lime);
      expect(styleOf('Continue with Google'), CiButtonStyle.primary);
      expect(styleOf('Continue with Apple'), CiButtonStyle.primary);
    });

    testWidgets('renders the heading, subhead and divider', (tester) async {
      await _pump(tester, isAndroid: false);
      expect(find.text('Get started'), findsOneWidget);
      expect(
          find.text("Track your player's development, game by game."),
          findsOneWidget);
      expect(find.text('or'), findsOneWidget);
    });

    testWidgets('sits on ink ground', (tester) async {
      await _pump(tester, isAndroid: false);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, CiColors.onInk.bg);
    });
  });

  group('legal links', () {
    testWidgets('both are present and tappable', (tester) async {
      // An app store review looks for these. Losing the recognizer turns them
      // into decorative text that still LOOKS like a link.
      await _pump(tester, isAndroid: false);

      final richText = tester.widget<RichText>(
        find
            .descendant(
                of: find.byType(Text), matching: find.byType(RichText))
            .last,
      );

      final spans = <InlineSpan>[];
      richText.text.visitChildren((s) {
        spans.add(s);
        return true;
      });

      TextSpan spanFor(String text) => spans
          .whereType<TextSpan>()
          .firstWhere((s) => s.text == text,
              orElse: () => throw StateError('no span for "$text"'));

      expect(spanFor('Terms of Service').recognizer, isNotNull);
      expect(spanFor('Privacy Policy').recognizer, isNotNull);
    });

    test('destinations match the ones v1 shipped', () {
      // Changing these silently would point users at the wrong policy.
      expect(kTermsUrl,
          'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/');
      expect(kPrivacyUrl, 'https://www.courtsideiq.app/policy');
    });
  });

  group('logo mark', () {
    testWidgets('is the primary mark: lime on the ink auth ground',
        (tester) async {
      // logo-mark.png was solid black and vanished on ink. The mark reads the
      // ground instead; on ink that is lime (Dot-burst C, 2026-09-28).
      await _pump(tester, isAndroid: false);
      final mark = tester.widget<CiLogoMark>(find.byType(CiLogoMark));
      expect(mark.tone, CiLogoTone.primary);
      final paint = tester.widget<CustomPaint>(find.descendant(
          of: find.byType(CiLogoMark), matching: find.byType(CustomPaint)));
      expect((paint.painter! as DotCMarkPainter).color, CiColors.onInk.mark);
    });

    testWidgets('stands alone at 96, no burst (Figma 251:965)',
        (tester) async {
      // The Dot-burst C is itself a burst; inside the old DotBurst the two
      // competed, so the burst went and the mark grew into its slot.
      await _pump(tester, isAndroid: false);
      expect(tester.getSize(find.byType(CiLogoMark)).width, 96);
      expect(find.byType(DotBurst), findsNothing);
    });
  });
}
