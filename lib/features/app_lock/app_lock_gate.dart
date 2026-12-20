// App lock screen and gate - local-first LF17 (PR 5)
//
// Figma: "App lock · Face ID (local-first)" 1393:6680 and
// "App lock · Fingerprint (Android, local-first)" 1430:2544.
//
// THE GATE SITS ABOVE THE ROUTER (MaterialApp.router's builder), so it covers
// every screen, sheet and dialog at once, and a deep link cannot slip past
// it. The app underneath stays built: unlocking puts a parent back exactly
// where they were, mid-game included.
//
// WHEN IT LOCKS
//   - on launch, when the lock is on;
//   - on coming back after [kAppLockGrace] or more in the background.
// Any step away from the app starts the clock, "inactive" included: on the
// iPhone 18 (iOS 26, scene lifecycle) going to the home screen reported only
// "inactive", never "paused", so waiting for "paused" never locked (found in
// the PR 5 device check). The Face ID sheet also makes the app "inactive",
// so every lifecycle change is ignored while the gate's own unlock runs; the
// Menu's one-time check comes back within seconds, well inside the grace.
//
// A PHONE THAT CANNOT CHECK ITS OWNER IS NEVER LOCKED. If the parent removes
// their passcode after turning the lock on, there is no way back in; the
// gate lets them through rather than strand their games.

import 'package:flutter/material.dart';

import '/backend/local/app_lock_service.dart' as svc;
import '/courtside_iq/app_lock/app_lock_policy.dart';
import '/courtside_iq/design/ci_theme.dart';
import '/courtside_iq/design/components/ci_button.dart';
import '/courtside_iq/design/components/ci_logo_mark.dart';
import '/courtside_iq/design/tokens/ci_colors.dart';
import '/courtside_iq/design/tokens/ci_metrics.dart';
import '/courtside_iq/design/tokens/ci_type.dart';
import '/features/premium/lifetime_status.dart' show isIosPlatform;

/// What the lock needs from the phone. Injectable so tests never touch
/// SharedPreferences or the Face ID sheet.
class AppLockActions {
  const AppLockActions({
    this.isOn = svc.isAppLockOn,
    this.setOn = svc.setAppLockOn,
    this.canLock = svc.deviceCanLock,
    this.unlock = svc.unlockWithDevice,
  });

  final Future<bool> Function() isOn;
  final Future<void> Function(bool) setOn;
  final Future<bool> Function() canLock;
  final Future<bool> Function() unlock;
}

class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.child,
    this.actions = const AppLockActions(),
    this.isIos,
    this.clock = DateTime.now,
  });

  final Widget child;
  final AppLockActions actions;

  /// Null means decide by the platform.
  final bool? isIos;

  final DateTime Function() clock;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  /// False until the setting is read, so a locked app never flashes its
  /// contents on launch.
  bool _ready = false;
  bool _locked = false;
  bool _unlocking = false;
  DateTime? _leftAt;

  bool get _ios => widget.isIos ?? isIosPlatform;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _start() async {
    final lock = await _shouldLockNow();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _locked = lock;
    });
    if (lock) _unlock();
  }

  Future<bool> _shouldLockNow() async {
    if (!await widget.actions.isOn()) return false;
    return widget.actions.canLock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_unlocking) return;
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _leftAt ??= widget.clock();
      case AppLifecycleState.resumed:
        _onResume();
      default:
        break;
    }
  }

  Future<void> _onResume() async {
    final leftAt = _leftAt;
    _leftAt = null;
    if (_locked) return;
    final on = await widget.actions.isOn();
    if (!shouldRelock(enabled: on, leftAt: leftAt, now: widget.clock())) {
      return;
    }
    if (!await widget.actions.canLock()) return;
    if (!mounted) return;
    setState(() => _locked = true);
    _unlock();
  }

  Future<void> _unlock() async {
    if (_unlocking) return;
    _unlocking = true;
    try {
      // The phone lost its passcode since the lock was turned on: let the
      // parent in rather than strand them.
      final ok = !await widget.actions.canLock() || await widget.actions.unlock();
      if (ok && mounted) setState(() => _locked = false);
    } finally {
      _unlocking = false;
      _leftAt = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final covered = !_ready || _locked;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: covered,
          child: TickerMode(enabled: !covered, child: widget.child),
        ),
        if (!_ready)
          const ColoredBox(color: CiPalette.inkDefault)
        else if (_locked)
          AppLockPage(isIos: _ios, onUnlock: _unlock),
      ],
    );
  }
}

/// 1393:6680 (iPhone) and 1430:2544 (Android).
class AppLockPage extends StatelessWidget {
  const AppLockPage({super.key, required this.isIos, required this.onUnlock});

  final bool isIos;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    return CiSurface.ink(
      child: Builder(
        builder: (context) {
          final c = CiColors.of(context);
          return Scaffold(
            backgroundColor: c.bg,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 55),
                    const Center(child: CiLogoMark(size: 96)),
                    const Spacer(),
                    Text(
                      AppLockCopy.title,
                      textAlign: TextAlign.center,
                      style: CiType.h1.copyWith(color: c.text),
                    ),
                    const SizedBox(height: CiSpace.s3),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 25),
                      child: Text(
                        AppLockCopy.body(ios: isIos),
                        textAlign: TextAlign.center,
                        style: CiType.body.copyWith(color: c.textMuted),
                      ),
                    ),
                    const Spacer(flex: 2),
                    CiButton(
                      label: AppLockCopy.unlock(ios: isIos),
                      style: CiButtonStyle.lime,
                      expand: true,
                      onPressed: onUnlock,
                    ),
                    const SizedBox(height: CiSpace.s3),
                    // The phone's own prompt offers the passcode or PIN; this
                    // opens the same prompt for a parent who would rather not
                    // look at the camera or touch the sensor.
                    TextButton(
                      onPressed: onUnlock,
                      style: TextButton.styleFrom(
                        foregroundColor: c.textMuted,
                        textStyle: CiType.body,
                      ),
                      child: Text(AppLockCopy.fallback(ios: isIos)),
                    ),
                    const SizedBox(height: CiSpace.s4),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
