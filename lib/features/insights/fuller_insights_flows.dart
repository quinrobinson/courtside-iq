// Fuller insights screens - local-first 2.2, Fuller insights PR 2.
//
// From the Local-first (2.2) page, section 5 · Fuller insights (1425:2093):
//   - the Menu row's tap, by state (fullerInsightsRowAction);
//   - the download sheet (1425:2181), the same ink sheet as Keep a backup;
//   - "Download without Wi-Fi?" (1425:2202), a neutral (ink) confirm;
//   - "Remove fuller insights?" (1425:2399), a destructive (orange) confirm;
//   - "Fuller insights are on" (1425:2298) and "The download didn't finish"
//     (1425:2305), shown once when a download ends, wherever the parent is.
//
// The download runs while the app is open; the sheet closes straight away.

import 'dart:async';

import 'package:flutter/material.dart';

import '/backend/ondevice_ai/fuller_insights_service.dart';
import '/courtside_iq/design/ci_theme.dart';
import '/courtside_iq/design/components/ci_button.dart';
import '/courtside_iq/design/components/ci_confirm_dialog.dart';
import '/courtside_iq/design/components/ci_feature_row.dart';
import '/courtside_iq/design/components/ci_logo_mark.dart';
import '/courtside_iq/design/components/ci_sheet.dart';
import '/courtside_iq/design/tokens/ci_colors.dart';
import '/courtside_iq/design/tokens/ci_metrics.dart';
import '/courtside_iq/design/tokens/ci_type.dart';
import '/courtside_iq/insights/fuller_insights.dart';

/// The copy, in one place so tests can check it against the frames.
abstract final class FullerInsightsCopy {
  static const rowLabel = 'Fuller insights';
  static const groupLabel = 'Insights';

  static const sheetTitle = 'Get fuller insights';
  static const sheetSub =
      'Every new game gets an insight written just for it, right on this '
      'phone.';
  static const privateTitle = 'Stays on this phone';
  static const privateBody =
      'Nothing about your players leaves it, and it works with no signal.';
  static const sizeTitle = 'One download, 3.1 GB';
  static const sizeBody =
      'Best on Wi-Fi. Keep using the app while it downloads. Remove it any '
      'time in Menu.';
  static const download = 'Download';
  static const notNow = 'Not now';

  static const wifiTitle = 'Download without Wi-Fi?';
  static const wifiBody =
      'This is a 3.1 GB download and you’re on mobile data. It may use a lot '
      'of your plan.';
  static const wifiConfirm = 'Download anyway';
  static const wifiCancel = 'Wait for Wi-Fi';

  static const readyTitle = 'Fuller insights are on';
  static const readyBody =
      'Your next game gets an insight written on this phone.';

  static const failedTitle = 'The download didn’t finish';
  static const failedBody =
      'Check your connection and free space. What’s downloaded so far is '
      'kept, so you can pick up where it stopped.';

  static const removeTitle = 'Remove fuller insights?';
  static const removeBody =
      'This frees 3.1 GB. Insights already written stay. New games go back '
      'to the standard insight.';
  static const removeConfirm = 'Remove';
}

/// A tap on the Menu row. [premium] is the parent's plan now; [openPaywall]
/// opens the Lifetime paywall on its insights slide.
Future<void> runFullerInsightsRow(
  BuildContext context, {
  required FullerInsightsService service,
  required bool premium,
  required Future<void> Function() openPaywall,
}) async {
  switch (fullerInsightsRowAction(premium: premium, state: service.state)) {
    case FullerInsightsRowAction.paywall:
      await openPaywall();
    case FullerInsightsRowAction.offerDownload:
      final wants = await showCiSheet<bool>(
        context,
        child: const FullerInsightsSheet(),
      );
      if (wants == true && context.mounted) {
        await startFullerInsightsDownload(context, service: service);
      }
    case FullerInsightsRowAction.resume:
      await startFullerInsightsDownload(context, service: service);
    case FullerInsightsRowAction.none:
      break;
    case FullerInsightsRowAction.remove:
      final ok = await showCiConfirmDialog(
        context,
        title: FullerInsightsCopy.removeTitle,
        message: FullerInsightsCopy.removeBody,
        confirmLabel: FullerInsightsCopy.removeConfirm,
      );
      if (ok) await service.remove();
  }
}

/// Starts (or resumes) the download, asking first on mobile data. Returns
/// straight away: the download runs on, and the row follows it.
Future<void> startFullerInsightsDownload(
  BuildContext context, {
  required FullerInsightsService service,
}) async {
  if (!await service.onWifi()) {
    if (!context.mounted) return;
    final ok = await showCiConfirmDialog(
      context,
      title: FullerInsightsCopy.wifiTitle,
      message: FullerInsightsCopy.wifiBody,
      confirmLabel: FullerInsightsCopy.wifiConfirm,
      cancelLabel: FullerInsightsCopy.wifiCancel,
      // Proceeding, not destroying: ink, as the frame has it.
      destructive: false,
    );
    if (!ok) return;
  }
  unawaited(service.start());
}

/// The facts the after-game offer depends on, injectable for tests.
class FullerInsightsOfferFacts {
  const FullerInsightsOfferFacts({
    required this.premium,
    required this.offered,
    required this.backupReminderDue,
  });

  final Future<bool> Function() premium;
  final Future<bool> Function() offered;
  final Future<bool> Function() backupReminderDue;
}

/// After a game is saved (PR 3, 1429:2276): the download sheet, once ever,
/// for a Premium parent on a phone that can run it. Not now leaves the Menu
/// row as the way in. True when it was shown.
Future<bool> maybeShowFullerInsightsOffer(
  BuildContext context, {
  required FullerInsightsService service,
  required FullerInsightsOfferFacts facts,
}) async {
  try {
    await service.init();
    // Cheapest checks first; the store and the platform only when needed.
    if (service.state != FullerInsightsState.off) return false;
    if (await service.offerShown()) return false;
    final due = fullerInsightsOfferDue(
      premium: await facts.premium(),
      offered: await facts.offered(),
      state: service.state,
      alreadyShown: false,
      backupReminderDue: await facts.backupReminderDue(),
    );
    if (!due || !context.mounted) return false;
  } catch (_) {
    // Never let the offer get in the way of a saved game.
    return false;
  }
  await service.markOfferShown();
  if (!context.mounted) return true;
  final wants = await showCiSheet<bool>(
    context,
    child: const FullerInsightsSheet(),
  );
  if (wants == true && context.mounted) {
    await startFullerInsightsDownload(context, service: service);
  }
  return true;
}

/// Shows "Fuller insights are on" or "The download didn't finish" once, when
/// a download ends, over whatever screen the parent is on. Installed at
/// launch with the app's root navigator.
class FullerInsightsNotices {
  FullerInsightsNotices(this.service, this.navigatorKey) {
    _last = service.state;
    service.addListener(_changed);
  }

  final FullerInsightsService service;
  final GlobalKey<NavigatorState> navigatorKey;
  late FullerInsightsState _last;

  void _changed() {
    final notice = fullerInsightsNotice(from: _last, to: service.state);
    _last = service.state;
    final context = navigatorKey.currentContext;
    if (notice == null || context == null || !context.mounted) return;
    unawaited(
      notice == FullerInsightsNotice.ready
          ? showCiAlertDialog(
              context,
              title: FullerInsightsCopy.readyTitle,
              message: FullerInsightsCopy.readyBody,
            )
          : showCiAlertDialog(
              context,
              title: FullerInsightsCopy.failedTitle,
              message: FullerInsightsCopy.failedBody,
            ),
    );
  }

  void dispose() => service.removeListener(_changed);
}

/// 1425:2181. True when the parent tapped Download.
class FullerInsightsSheet extends StatelessWidget {
  const FullerInsightsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: CiSurface.ink(
        child: Builder(
          builder: (context) {
            final c = CiColors.of(context);
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: CiSpace.screen),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CiSheetHandle(),
                    const SizedBox(
                      height: 184,
                      child: Center(child: CiLogoMark(size: 96)),
                    ),
                    Text(
                      FullerInsightsCopy.sheetTitle,
                      textAlign: TextAlign.center,
                      style: CiType.sectionTitle.copyWith(
                        color: c.text,
                        fontWeight: CiWeight.bold,
                      ),
                    ),
                    const SizedBox(height: CiSpace.s1),
                    Text(
                      FullerInsightsCopy.sheetSub,
                      textAlign: TextAlign.center,
                      style: CiType.bodySm.copyWith(color: c.textMuted),
                    ),
                    const SizedBox(height: CiSpace.s3),
                    CiFeatureRow(
                      glyph: CiSvgGlyph(kCiGlyphShield, color: c.text),
                      title: FullerInsightsCopy.privateTitle,
                      body: FullerInsightsCopy.privateBody,
                    ),
                    const SizedBox(height: CiSpace.s5),
                    CiFeatureRow(
                      glyph: CiSvgGlyph(kCiGlyphFileDownload, color: c.text),
                      title: FullerInsightsCopy.sizeTitle,
                      body: FullerInsightsCopy.sizeBody,
                    ),
                    // 24 above the button (Quin, 2026-12-20): at 12 a
                    // three-line feature row ran into it.
                    const SizedBox(height: CiSpace.s6),
                    CiButton(
                      label: FullerInsightsCopy.download,
                      style: CiButtonStyle.lime,
                      expand: true,
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                    const SizedBox(height: CiSpace.s2),
                    Semantics(
                      button: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).pop(false),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: CiSpace.s3,
                          ),
                          child: Text(
                            FullerInsightsCopy.notNow,
                            textAlign: TextAlign.center,
                            style: CiType.bodySm.copyWith(color: c.textMuted),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: CiSpace.s2),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
