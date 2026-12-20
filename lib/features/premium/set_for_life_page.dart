// You're set for life — local-first LF17 (PR 4)
//
// Measured from Local-first (2.2) › 4 · Premium:
//   iOS      1390:6796  the thank-you, then the orange-icon callout "One step
//                       left: cancel your subscription", then "I'll do it
//                       later" (outline) over "Open subscription settings"
//                       (orange)
//   Android  1390:6844  the thank-you, the muted "We've cancelled..." line,
//                       and one lime "Got it"
//
// Shown once, on the first open after the update, to a parent who ever
// subscribed and is now premium (lifetime_status.dart decides). "I'll do it
// later" leads to Today, where the cancel reminder keeps asking until the
// store reports the plan cancelled.

import 'package:flutter/material.dart';

import '/courtside_iq/design/ci_theme.dart';
import '/courtside_iq/design/components/ci_button.dart';
import '/courtside_iq/design/components/ci_logo_mark.dart';
import '/courtside_iq/design/tokens/ci_colors.dart';
import '/courtside_iq/design/tokens/ci_metrics.dart';
import '/courtside_iq/design/tokens/ci_type.dart';
import 'lifetime_status.dart';
import 'subscription_management.dart';

/// Shows the screen full-screen, over whatever is open. Returns when the
/// parent leaves it.
Future<void> showSetForLife(
  BuildContext context, {
  required bool isIos,
  RenewingPlan? renewing,
  Future<void> Function() onManage = openStoreSubscriptions,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) =>
        SetForLifePage(isIos: isIos, renewing: renewing, onManage: onManage),
  ),
);

class SetForLifePage extends StatelessWidget {
  const SetForLifePage({
    super.key,
    required this.isIos,
    this.renewing,
    this.onManage = openStoreSubscriptions,
  });

  final bool isIos;

  /// The old plan, when it will still renew. iOS names its date and price.
  final RenewingPlan? renewing;

  final Future<void> Function() onManage;

  static const String body =
      'Courtside IQ is now a one-time purchase. Since you subscribed, it’s '
      'yours for life, free. Thank you for being here early.';

  @override
  Widget build(BuildContext context) {
    return CiSurface.ink(
      child: Builder(
        builder: (context) {
          final c = CiColors.of(context);
          void close() => Navigator.of(context).maybePop();
          return Scaffold(
            backgroundColor: c.bg,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: CiSpace.s5),
                    const Center(child: CiLogoMark(size: 96)),
                    const Spacer(),
                    Text(
                      'THANK YOU',
                      textAlign: TextAlign.center,
                      style: CiType.label.copyWith(color: c.accentGood),
                    ),
                    const SizedBox(height: CiSpace.s3),
                    Text(
                      'You’re set for life',
                      textAlign: TextAlign.center,
                      style: CiType.h1.copyWith(color: c.text),
                    ),
                    const SizedBox(height: CiSpace.s3),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 25),
                      child: Text(
                        body,
                        textAlign: TextAlign.center,
                        style: CiType.body.copyWith(color: c.textMuted),
                      ),
                    ),
                    const SizedBox(height: CiSpace.s6),
                    if (isIos)
                      _CancelCallout(line: setForLifeCancelLine(renewing))
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 25),
                        child: Text(
                          'We’ve cancelled your subscription, so you won’t be '
                          'charged again.',
                          textAlign: TextAlign.center,
                          style: CiType.bodySm.copyWith(color: c.textFaint),
                        ),
                      ),
                    const Spacer(),
                    if (isIos) ...[
                      CiButton(
                        label: 'I’ll do it later',
                        style: CiButtonStyle.outline,
                        expand: true,
                        onPressed: close,
                      ),
                      const SizedBox(height: CiSpace.s4),
                      CiButton(
                        label: 'Open subscription settings',
                        style: CiButtonStyle.orange,
                        expand: true,
                        onPressed: () async {
                          await onManage();
                          close();
                        },
                      ),
                    ] else
                      CiButton(
                        label: 'Got it',
                        style: CiButtonStyle.lime,
                        expand: true,
                        onPressed: close,
                      ),
                    const SizedBox(height: CiSpace.s5),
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

/// The 1390:6796 callout: sunk card, radius 16, the orange warning icon the
/// app uses for "something needs you" (as on the insight error).
class _CancelCallout extends StatelessWidget {
  const _CancelCallout({required this.line});

  final String line;

  @override
  Widget build(BuildContext context) {
    final c = CiColors.of(context);
    return Container(
      padding: const EdgeInsets.all(CiSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceSunk,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.error_outline,
                  size: 18,
                  color: c.accentEnergy,
                ),
              ),
              const SizedBox(width: CiSpace.s2),
              Expanded(
                child: Text(
                  'One step left: cancel your subscription',
                  style: CiType.h4.copyWith(color: c.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(line, style: CiType.bodySm.copyWith(color: c.textMuted)),
        ],
      ),
    );
  }
}

/// Shows "You're set for life" if it is due, and remembers it was shown.
/// Never throws: the worst case is that it shows on a later open.
Future<void> maybeShowSetForLife(
  BuildContext context,
  LifetimeFacts facts, {
  bool? isIos,
}) async {
  final ios = isIos ?? isIosPlatform;
  try {
    if (!shouldShowSetForLife(facts,
        isIos: ios, alreadySeen: await setForLifeSeen())) {
      return;
    }
    await markSetForLifeSeen();
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  await showSetForLife(context, isIos: ios, renewing: facts.renewing);
}
