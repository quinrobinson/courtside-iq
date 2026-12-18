// CiFeatureRow — a 48 sunk icon tile beside a title and one line of body.
//
// Shared by the "What's new" sheet (892:3184) and the backup reminder
// (1390:6622), which draw the same row: tile #1E1E1E on ink, radius 12, a
// 24pt glyph, then SemiBold 15 title over Regular 13 muted body. It was a
// private copy inside the What's New sheet until the second screen needed it.

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../tokens/ci_colors.dart';
import '../tokens/ci_metrics.dart';
import '../tokens/ci_type.dart';

class CiFeatureRow extends StatelessWidget {
  const CiFeatureRow({
    super.key,
    required this.glyph,
    required this.title,
    required this.body,
  });

  final Widget glyph;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = CiColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.surfaceSunk,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
          ),
          child: glyph,
        ),
        const SizedBox(width: CiSpace.s4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 2),
              Text(title, style: CiType.rowTitle.copyWith(color: c.text)),
              const SizedBox(height: 3),
              Text(body, style: CiType.bodyXs.copyWith(color: c.textMuted)),
            ],
          ),
        ),
      ],
    );
  }
}

/// A tinted 24pt glyph from an SVG string, for the tile above.
class CiSvgGlyph extends StatelessWidget {
  const CiSvgGlyph(this.svg, {super.key, required this.color});
  final String svg;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 24,
        height: 24,
        child: SvgPicture.string(
          svg,
          colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        ),
      );
}

// Drawn here because they are not part of the nav set: the same 24-box, 1.75
// stroke, rounded-join language as CiNavIcon so they sit beside it cleanly.
const String kCiGlyphShield =
    '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" '
    'xmlns="http://www.w3.org/2000/svg">'
    '<path d="M12 3L19 5.4V11C19 15.4 16.1 18.8 12 20.2C7.9 18.8 5 15.4 5 11V5.4L12 3Z" '
    'stroke="#FFFFFF" stroke-width="1.75" stroke-linejoin="round"/>'
    '<path d="M9 11.6L11.1 13.7L15 9.4" stroke="#FFFFFF" stroke-width="1.75" '
    'stroke-linecap="round" stroke-linejoin="round"/></svg>';

/// A document with a down arrow (1390:6622's "icon/file-download").
const String kCiGlyphFileDownload =
    '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" '
    'xmlns="http://www.w3.org/2000/svg">'
    '<path d="M14 3H7.5C6.7 3 6 3.7 6 4.5V19.5C6 20.3 6.7 21 7.5 21H16.5C17.3 21 18 20.3 18 19.5V7L14 3Z" '
    'stroke="#FFFFFF" stroke-width="1.75" stroke-linejoin="round"/>'
    '<path d="M14 3V7H18" stroke="#FFFFFF" stroke-width="1.75" '
    'stroke-linejoin="round"/>'
    '<path d="M12 10.5V16.5M9.5 14L12 16.5L14.5 14" stroke="#FFFFFF" '
    'stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/></svg>';
