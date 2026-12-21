// Fuller insights - the rules, with no Flutter or platform imports.
//
// "Fuller insights" is the optional download of an open model (Gemma 4 E2B)
// that writes the per-game insight and the player story on the phone, for
// Premium parents whose phone has no built-in model. Approved design: Figma
// uvHb6HXvIVFwzSSXPtEVoc, Local-first (2.2) page, section "5 - Fuller
// insights" (1425:2093).
//
// Order of writers, decided here and nowhere else:
//   1. the phone's built-in model, when it is available (Apple's, LF13)
//   2. the downloaded model, for a Premium parent who has it switched on
//   3. the templates (LF14)
// Every model reply still goes through the same fact check and one retry in
// ondevice_insight_engine.dart, and falls back to a template when it fails.
//
// The download and the phone checks live in
// lib/backend/ondevice_ai/fuller_insights_service.dart.

/// What the Menu row shows (Off, Downloading, Paused, On).
enum FullerInsightsState { off, downloading, paused, on }

/// Who writes the next insight.
enum InsightWriter { builtIn, fuller, template }

/// What a stored insight says made it (`model` in the insight JSON).
const String kFullerInsightsModel = 'gemma-4-e2b';

// The one model file, pinned. This exact file passed the 25-case check on an
// iPhone on 2026-12-18 (16 of 20 game notes, 5 of 5 stories, about 1.7 s a
// note). Changing any of these four values means running the cases again.
const String kFullerInsightsRepo = 'unsloth/gemma-4-E2B-it-GGUF';
const String kFullerInsightsRevision =
    '0314792d7f1f7e229411f620751375812bb9faf2';
const String kFullerInsightsFile = 'gemma-4-E2B-it-Q4_K_M.gguf';
const String kFullerInsightsSha256 =
    '740185b21d22ceb83a11c3aa62ad5842ef32c70f6096d756bbee85a1e4ec34b8';

/// The download size, for the copy ("3.1 GB") and the progress bar.
const int kFullerInsightsBytes = 3106738272;

/// The least memory a phone must report before the download is offered.
///
/// PROVISIONAL. Two phones have been tested: one that reports 3.6 GB took ten
/// minutes a note, and a recent iPhone took 1.7 seconds. Nothing in between.
/// A phone sold as "6 GB" reports a little under that, so the line sits at
/// 5 GB. The engine's 30-second limit is the backstop: a phone that passes
/// this and is still too slow gets the template insight.
const int kFullerInsightsMinMemoryBytes = 5 * 1024 * 1024 * 1024;

/// Whether this phone is offered the download at all: enough memory, and no
/// built-in model already doing the job. [memoryBytes] is null when the phone
/// would not say, which counts as no.
bool fullerInsightsOffered({
  required int? memoryBytes,
  required bool builtInAvailable,
}) =>
    !builtInAvailable &&
    memoryBytes != null &&
    memoryBytes >= kFullerInsightsMinMemoryBytes;

/// Whether the Menu shows the Fuller insights row. Shown when the download is
/// offered, and also whenever something is already on the phone, so a parent
/// can always remove 3 GB they downloaded, even if the phone has since gained
/// a built-in model.
bool fullerInsightsRowVisible({
  required bool offered,
  required FullerInsightsState state,
}) => offered || state != FullerInsightsState.off;

/// Who writes the next insight.
bool _usable(FullerInsightsState s) => s == FullerInsightsState.on;

InsightWriter chooseInsightWriter({
  required bool builtInAvailable,
  required bool premium,
  required FullerInsightsState state,
}) {
  if (builtInAvailable) return InsightWriter.builtIn;
  if (premium && _usable(state)) return InsightWriter.fuller;
  return InsightWriter.template;
}

/// Total memory from Android's `/proc/meminfo`, in bytes. Null if the line is
/// missing or unreadable.
int? parseMemTotalBytes(String meminfo) {
  final m = RegExp(
    r'^MemTotal:\s+(\d+)\s*kB',
    multiLine: true,
  ).firstMatch(meminfo);
  final kb = m == null ? null : int.tryParse(m.group(1)!);
  return kb == null ? null : kb * 1024;
}

/// What a download that was running when the app closed should do on the next
/// launch. It carries on by itself only on Wi-Fi; on mobile data it waits as
/// Paused, so 3 GB is never spent on a plan without the parent saying so.
FullerInsightsState stateOnLaunch({
  required FullerInsightsState saved,
  required bool modelFilePresent,
  required bool onWifi,
}) {
  switch (saved) {
    case FullerInsightsState.on:
      // The file can vanish (the phone cleared storage, a restore from backup).
      return modelFilePresent
          ? FullerInsightsState.on
          : FullerInsightsState.off;
    case FullerInsightsState.downloading:
      return onWifi
          ? FullerInsightsState.downloading
          : FullerInsightsState.paused;
    case FullerInsightsState.paused:
    case FullerInsightsState.off:
      return saved;
  }
}

/// The Menu's Fuller insights row value (frames 1425:2094, 2211, 2312,
/// 1428:2237). A Free parent with nothing downloaded sees "Premium": the row
/// sells it rather than offering a download they can't use. Anything already
/// on the phone shows its real state, so it can always be removed.
String fullerInsightsRowValue({
  required bool premium,
  required FullerInsightsState state,
  required double progress,
}) {
  if (!premium && state == FullerInsightsState.off) return 'Premium';
  return switch (state) {
    FullerInsightsState.off => 'Off',
    FullerInsightsState.downloading =>
      'Downloading ${(progress.clamp(0, 1) * 100).floor()}%',
    FullerInsightsState.paused => 'Paused',
    FullerInsightsState.on => 'On',
  };
}

/// What a tap on the row does.
enum FullerInsightsRowAction { paywall, offerDownload, resume, none, remove }

FullerInsightsRowAction fullerInsightsRowAction({
  required bool premium,
  required FullerInsightsState state,
}) {
  if (!premium && state == FullerInsightsState.off) {
    return FullerInsightsRowAction.paywall;
  }
  return switch (state) {
    FullerInsightsState.off => FullerInsightsRowAction.offerDownload,
    FullerInsightsState.paused => FullerInsightsRowAction.resume,
    FullerInsightsState.downloading => FullerInsightsRowAction.none,
    FullerInsightsState.on => FullerInsightsRowAction.remove,
  };
}

/// Which one-time message a change of state earns (1425:2298, 1425:2305).
/// Only the end of a download speaks; removing, launching and resuming stay
/// quiet.
enum FullerInsightsNotice { ready, couldNotFinish }

FullerInsightsNotice? fullerInsightsNotice({
  required FullerInsightsState from,
  required FullerInsightsState to,
}) {
  if (from != FullerInsightsState.downloading) return null;
  return switch (to) {
    FullerInsightsState.on => FullerInsightsNotice.ready,
    FullerInsightsState.paused => FullerInsightsNotice.couldNotFinish,
    _ => null,
  };
}

/// Whether to show the one-time Fuller insights offer after a saved game
/// (PR 3, 1429:2276). Once ever, only to a Premium parent on a phone offered
/// the download who doesn't have it yet. Never in the same save as the
/// backup reminder, which goes first: the offer waits for a later save.
bool fullerInsightsOfferDue({
  required bool premium,
  required bool offered,
  required FullerInsightsState state,
  required bool alreadyShown,
  required bool backupReminderDue,
}) =>
    premium &&
    offered &&
    state == FullerInsightsState.off &&
    !alreadyShown &&
    !backupReminderDue;

