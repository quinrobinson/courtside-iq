// Move gate - local-first LF17 (PR 1)
//
// The one-time "Bringing over" flow for a parent who used Courtside IQ before
// local-first: Copying, then Done or Couldn't finish. Figma, Screens page,
// section 1 · Entry & Auth (approved 2026-12-17):
//
//   Copying          1389:6551
//   Done             1389:6598
//   Couldn't finish  1389:6645
//
// Measured from those frames: ink ground, logo mark 96 at top 102, lime eyebrow
// (label style) at 330, centred h1 at 357, muted body 300 wide at 404, progress
// 300 x 6 (track white 15%, lime fill, radius 3) at 500, actions pinned to the
// bottom (outline "Try later" above lime "Try again", 16 apart).
//
// It sits OUTERMOST in the nav shell, around FirstRunGate: a returning parent's
// games must be on the phone before first-run decides whether they are new,
// or every returning parent would be welcomed as a stranger with no players.
//
// A parent who signed in but whose move is not finished never sees their app
// read an empty phone: until the move finishes the app stays on the server
// (see phone_move.dart), and "Try later" keeps it there for this session.

import 'package:flutter/material.dart';

import '/backend/local/phone_move.dart';
import '/courtside_iq/design/ci_theme.dart';
import '/courtside_iq/design/components/ci_button.dart';
import '/courtside_iq/design/components/ci_logo_mark.dart';
import '/courtside_iq/design/tokens/ci_colors.dart';
import '/courtside_iq/design/tokens/ci_metrics.dart';
import '/courtside_iq/design/tokens/ci_type.dart';

enum _Stage { copying, done, failed, settled }

class MoveGate extends StatefulWidget {
  const MoveGate({
    super.key,
    required this.child,
    this.policy = const PhoneMovePolicy(),
  });

  /// The app, shown once this phone owes no move.
  final Widget child;
  final MovePolicy policy;

  @override
  State<MoveGate> createState() => _MoveGateState();
}

class _MoveGateState extends State<MoveGate> {
  late _Stage _stage;
  double _progress = 0;
  int? _players;
  int? _games;

  @override
  void initState() {
    super.initState();
    // Synchronous, so a phone that owes nothing shows the app on frame one.
    _stage = widget.policy.owed ? _Stage.copying : _Stage.settled;
    if (_stage == _Stage.copying) _run();
  }

  Future<void> _run() async {
    setState(() {
      _stage = _Stage.copying;
      _progress = 0;
    });
    try {
      final result = await widget.policy.run(
        onProgress: (f) {
          if (mounted) setState(() => _progress = f);
        },
        onCounts: (p, g) {
          if (mounted) {
            setState(() {
              _players = p;
              _games = g;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _players = result.players;
        _games = result.games;
        _stage = _Stage.done;
      });
    } catch (_) {
      if (mounted) setState(() => _stage = _Stage.failed);
    }
  }

  void _later() {
    widget.policy.later();
    setState(() => _stage = _Stage.settled);
  }

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      _Stage.settled => widget.child,
      _Stage.copying => _MoveScreen(
        // The copy must finish or fail on its own; back does not abandon it.
        canPop: false,
        eyebrow: 'ALMOST THERE',
        title: 'Copying your games',
        body: _players == null
            ? 'Keep the app open, this only takes a few seconds.'
            : '${_counts(_players!, _games!)}. '
                  'Keep the app open, this only takes a few seconds.',
        progress: _progress,
      ),
      _Stage.done => _MoveScreen(
        eyebrow: 'ALL SET',
        title: 'Your games are here',
        body: (_players ?? 0) == 0
            ? 'Everything is on this phone now. '
                  'You won’t need to sign in again.'
            : '${_counts(_players!, _games!)} are on this phone now. '
                  'You won’t need to sign in again.',
        primaryLabel: 'Go to Today',
        onPrimary: () => setState(() => _stage = _Stage.settled),
      ),
      _Stage.failed => _MoveScreen(
        eyebrow: 'NOT YET',
        title: 'We couldn’t finish',
        body:
            'Nothing was lost. Your games are still safe in your account. '
            'Check your connection and try again.',
        secondaryLabel: 'Try later',
        onSecondary: _later,
        primaryLabel: 'Try again',
        onPrimary: _run,
      ),
    };
  }
}

/// "3 players and 42 games", "1 player and 1 game".
String _counts(int players, int games) =>
    '$players ${players == 1 ? 'player' : 'players'} and '
    '$games ${games == 1 ? 'game' : 'games'}';

/// The shared layout of the three bringing-over screens.
class _MoveScreen extends StatelessWidget {
  const _MoveScreen({
    required this.eyebrow,
    required this.title,
    required this.body,
    this.progress,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.canPop = true,
  });

  final String eyebrow;
  final String title;
  final String body;

  /// 0 to 1. Null hides the bar.
  final double? progress;

  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool canPop;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: canPop,
      child: CiSurface.ink(
        statusBar: true,
        child: Builder(
          builder: (context) {
            final c = CiColors.of(context);
            return Scaffold(
              backgroundColor: c.bg,
              body: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: IntrinsicHeight(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              CiSpace.screen,
                              // 102 in the frame, less a ~47 status bar.
                              CiSpace.s10,
                              CiSpace.screen,
                              CiSpace.s6,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Center(child: CiLogoMark(size: 96)),
                                const SizedBox(height: 132),
                                Text(
                                  eyebrow,
                                  textAlign: TextAlign.center,
                                  style: CiType.label.copyWith(
                                    color: c.accentGood,
                                  ),
                                ),
                                const SizedBox(height: CiSpace.s3),
                                Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  style: CiType.h1.copyWith(color: c.text),
                                ),
                                const SizedBox(height: CiSpace.s3),
                                Center(
                                  child: SizedBox(
                                    width: 300,
                                    child: Text(
                                      body,
                                      textAlign: TextAlign.center,
                                      style: CiType.body.copyWith(
                                        color: c.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                                if (progress != null) ...[
                                  const SizedBox(height: 50),
                                  Center(child: _ProgressBar(value: progress!)),
                                ],
                                const Spacer(),
                                if (secondaryLabel != null) ...[
                                  const SizedBox(height: CiSpace.s6),
                                  CiButton(
                                    label: secondaryLabel!,
                                    style: CiButtonStyle.outline,
                                    expand: true,
                                    onPressed: onSecondary,
                                  ),
                                ],
                                if (primaryLabel != null) ...[
                                  const SizedBox(height: CiSpace.s4),
                                  CiButton(
                                    label: primaryLabel!,
                                    style: CiButtonStyle.lime,
                                    expand: true,
                                    onPressed: onPrimary,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final c = CiColors.of(context);
    return Semantics(
      label: 'Copying your games',
      value: '${(value * 100).round()} percent',
      child: SizedBox(
        width: 300,
        height: 6,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(color: c.text.withValues(alpha: 0.15)),
              ),
              // Eases between steps so the bar glides rather than jumps a
              // table at a time.
              TweenAnimationBuilder<double>(
                tween: Tween(end: value.clamp(0, 1)),
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                builder: (context, v, _) => FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: v,
                  child: ColoredBox(color: c.accentGood),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
