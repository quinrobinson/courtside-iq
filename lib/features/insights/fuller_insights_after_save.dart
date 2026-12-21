// The one-time Fuller insights offer after a saved game - PR 3 (1429:2276).
//
// Hung off every live-game flow (a new game, and a game resumed from Today or
// Games) through LiveGameFlow.afterSave. It waits for the screen the save
// leads to, then shows the download sheet over it, at most once ever.

import 'package:flutter/scheduler.dart';

import '/backend/local/backup_service.dart' as backup;
import '/backend/local/phone_move.dart';
import '/backend/ondevice_ai/app_insight_engine.dart'
    show fullerInsightsOfferedHere;
import '/backend/ondevice_ai/fuller_insights_service.dart';
import '/features/home/entitlement_status.dart';
import '/flutter_flow/nav/nav.dart' show appNavigatorKey;
import 'fuller_insights_flows.dart';

const FullerInsightsOfferFacts _appFacts = FullerInsightsOfferFacts(
  premium: _premium,
  offered: fullerInsightsOfferedHere,
  backupReminderDue: _backupDue,
);

Future<bool> _premium() async =>
    await fetchEntitlementStatus() == EntitlementStatus.premium;

Future<bool> _backupDue() async => (await backup.backupReminderState()).due;

/// LiveGameFlow.afterSave for the app. Local-first phones that hold their
/// games only.
void fullerInsightsAfterSave() {
  if (!phoneSettled) return;
  // The save closes the flow and routes to the next screen; show the offer
  // over that screen, not the one being torn down.
  SchedulerBinding.instance.addPostFrameCallback((_) {
    final context = appNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    maybeShowFullerInsightsOffer(
      context,
      service: FullerInsightsService.instance,
      facts: _appFacts,
    );
  });
}
