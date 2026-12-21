// Keep a backup — local-first LF17 (PR 3)
//
// Measured from 1390:6622 (Local-first (2.2) › 3 · Menu & your data): an ink
// sheet with the grabber, the mark at 96, "Keep a backup" Bold 24, a muted
// line with the game count, two CiFeatureRows (phone backup, a file you keep),
// a lime "Save a backup file" and a muted "Not now".
//
// Shown on Today once enough games are logged without a backup (the rule and
// its numbers live in backup.dart, backupReminderDue). It never blocks: a
// swipe down counts as Not now.

import 'package:flutter/material.dart';

import '/courtside_iq/design/ci_theme.dart';
import '/courtside_iq/design/components/ci_button.dart';
import '/courtside_iq/design/components/ci_feature_row.dart';
import '/courtside_iq/design/components/ci_logo_mark.dart';
import '/courtside_iq/design/components/ci_sheet.dart';
import '/courtside_iq/design/tokens/ci_colors.dart';
import '/courtside_iq/design/tokens/ci_metrics.dart';
import '/courtside_iq/design/tokens/ci_type.dart';

enum BackupReminderChoice { save, notNow }

/// Null (swiped away) is treated as Not now by the caller.
Future<BackupReminderChoice?> showBackupReminder(
  BuildContext context, {
  required int games,
}) => showCiSheet<BackupReminderChoice>(
  context,
  child: BackupReminderSheet(games: games),
);

class BackupReminderSheet extends StatelessWidget {
  const BackupReminderSheet({super.key, required this.games});

  final int games;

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
                      'Keep a backup',
                      textAlign: TextAlign.center,
                      style: CiType.sectionTitle.copyWith(
                        color: c.text,
                        fontWeight: CiWeight.bold,
                      ),
                    ),
                    const SizedBox(height: CiSpace.s1),
                    Text(
                      'You’ve logged $games games. Save a copy you can keep.',
                      textAlign: TextAlign.center,
                      style: CiType.bodySm.copyWith(color: c.textMuted),
                    ),
                    const SizedBox(height: CiSpace.s3),
                    CiFeatureRow(
                      glyph: CiSvgGlyph(kCiGlyphShield, color: c.text),
                      title: 'Saved on this phone',
                      body:
                          'Your phone’s own backup usually keeps a copy too, '
                          'if it’s turned on.',
                    ),
                    const SizedBox(height: CiSpace.s5),
                    CiFeatureRow(
                      glyph: CiSvgGlyph(kCiGlyphFileDownload, color: c.text),
                      title: 'A file you choose where to keep',
                      body:
                          'Save it to Files, iCloud Drive or Google Drive. '
                          'Open it on a new phone to bring everything back.',
                    ),
                    // 24 above the button (Quin, 2026-12-20): at 12 a
                    // three-line feature row ran into it.
                    const SizedBox(height: CiSpace.s6),
                    CiButton(
                      label: 'Save a backup file',
                      style: CiButtonStyle.lime,
                      expand: true,
                      onPressed: () =>
                          Navigator.of(context).pop(BackupReminderChoice.save),
                    ),
                    const SizedBox(height: CiSpace.s2),
                    Semantics(
                      button: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(
                          context,
                        ).pop(BackupReminderChoice.notNow),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: CiSpace.s3,
                          ),
                          child: Text(
                            'Not now',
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
