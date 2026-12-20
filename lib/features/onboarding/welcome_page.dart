// Welcome — local-first LF17 PR 2
//
// Measured from Screens / Welcome (local-first) 1389:6431. Same skeleton as
// Auth Landing 251:965, so the two screens a parent can move between share
// every position:
//
//   ground   #0F0F0F, ink
//   back     40x40 IconButton, top 52
//   mark     LogoMark Primary at 96, in the burst's old 220 slot
//   title    "Ready for tip-off" ExtraBold 34, centred, top 320
//   sub      Regular 16, muted, centred, 330 wide
//   CTA      lime pill h48 "Get started", top 704
//   footer   Regular 13, "Used Courtside IQ before?" muted, then
//            "Bring over your games" lime semibold, top 772
//
// Only local-first builds reach it: onboarding's Get Started lands here
// instead of the sign-in screen, because a local-first parent never needs an
// account. Get started settles this phone as home with nothing on it (the
// guided first-run then welcomes them). The footer is for a parent with games
// in their old account: it opens the one remaining sign-in screen, which
// copies those games onto the phone.

import 'package:flutter/material.dart';

import '/backend/local/phone_move.dart';
import '/courtside_iq/design/ci_theme.dart';
import '/courtside_iq/design/components/ci_avatar.dart';
import '/courtside_iq/design/components/ci_button.dart';
import '/courtside_iq/design/components/ci_logo_mark.dart';
import '/courtside_iq/design/tokens/ci_colors.dart';
import '/courtside_iq/design/tokens/ci_metrics.dart';
import '/courtside_iq/design/tokens/ci_type.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key, this.onStartFresh});

  /// Settles the phone as home. Null means the real one; tests pass a fake.
  final Future<void> Function()? onStartFresh;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  bool _busy = false;

  Future<void> _getStarted() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await (widget.onStartFresh ?? startFreshOnPhone)();
      if (!mounted) return;
      context.goNamed(HomeWidget.routeName);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.goNamed(OnBoardWidget.routeName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CiSurface.ink(
      statusBar: true,
      child: Builder(builder: (context) {
        final c = CiColors.of(context);
        return Scaffold(
          backgroundColor: c.bg,
          body: SafeArea(
            child: LayoutBuilder(builder: (context, box) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: CiSpace.screen),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: CiSpace.s3),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: CiIconButton(
                              icon: Icons.chevron_left,
                              onDark: true,
                              semanticLabel: 'Back',
                              onPressed: _back,
                            ),
                          ),
                          const SizedBox(
                            height: 220,
                            child: Center(child: CiLogoMark(size: 96)),
                          ),
                          const SizedBox(height: CiSpace.s6),
                          Text('Ready for tip-off',
                              textAlign: TextAlign.center,
                              style: CiType.h1.copyWith(color: c.text)),
                          const SizedBox(height: CiSpace.s3),
                          Text(
                            'Track your player’s development, game by game. '
                            'Everything stays on this phone, no account needed.',
                            textAlign: TextAlign.center,
                            style: CiType.body.copyWith(color: c.textMuted),
                          ),
                          const Spacer(),
                          const SizedBox(height: CiSpace.s8),
                          CiButton(
                            label: 'Get started',
                            style: CiButtonStyle.lime,
                            expand: true,
                            onPressed: _busy ? null : _getStarted,
                          ),
                          const SizedBox(height: CiSpace.s4),
                          _BringOverFooter(
                            onTap: _busy
                                ? null
                                : () => context
                                    .pushNamed(UserAuthWidget.routeName),
                          ),
                          const SizedBox(height: CiSpace.s4),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        );
      }),
    );
  }
}

/// "Used Courtside IQ before? Bring over your games". One tappable node, read
/// aloud as it reads on screen (the same pattern as onboarding's sign-in line).
class _BringOverFooter extends StatelessWidget {
  const _BringOverFooter({required this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = CiColors.of(context);
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: 'Used Courtside IQ before? Bring over your games',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: CiSpace.s3),
          child: Text.rich(
            TextSpan(
              style: CiType.bodySm.copyWith(color: c.textMuted),
              children: [
                const TextSpan(text: 'Used Courtside IQ before? '),
                TextSpan(
                  text: 'Bring over your games',
                  style: CiType.bodySm.copyWith(
                    color: c.accentGood,
                    fontWeight: CiWeight.semiBold,
                  ),
                ),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
