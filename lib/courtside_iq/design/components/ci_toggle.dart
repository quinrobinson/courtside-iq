// Toggle - LF17 PR 5
//
// Figma: Components > "Toggle" (1430:2491), State = Off | On. Made for the
// App lock row and meant for any on/off setting after it.
//
//   51 x 31, pill track, 27 knob inset 2
//   Off  track gray/200, knob white with a soft shadow
//   On   track ink, knob lime
//
// INK ON, NOT LIME ON. A lime track on a white screen is too faint to read as
// a shape; the lime lives in the knob, where it marks "on" against the ink.
// The colours are palette constants rather than CiColors roles because the
// frame binds the raw palette, and the switch must look the same on every
// surface it sits on.

import 'package:flutter/material.dart';

import '../tokens/ci_colors.dart';

class CiToggle extends StatelessWidget {
  const CiToggle({super.key, required this.value, this.onChanged});

  final bool value;

  /// Null draws the switch but ignores taps (a row that owns the tap).
  final ValueChanged<bool>? onChanged;

  static const double width = 51;
  static const double height = 31;
  static const double _knob = 27;
  static const double _inset = 2;
  static const Duration _move = Duration(milliseconds: 180);

  @override
  Widget build(BuildContext context) {
    final track = value ? CiPalette.inkDefault : CiPalette.gray200;
    final knob = value ? CiPalette.lime : CiPalette.white;
    final toggle = AnimatedContainer(
      duration: _move,
      curve: Curves.easeOut,
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: AnimatedAlign(
        duration: _move,
        curve: Curves.easeOut,
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.all(_inset),
          child: AnimatedContainer(
            duration: _move,
            width: _knob,
            height: _knob,
            decoration: BoxDecoration(
              color: knob,
              shape: BoxShape.circle,
              boxShadow: value
                  ? null
                  : const [
                      BoxShadow(
                        color: Color(0x2E000000),
                        offset: Offset(0, 1),
                        blurRadius: 3,
                      ),
                    ],
            ),
          ),
        ),
      ),
    );
    if (onChanged == null) return toggle;
    return Semantics(
      toggled: value,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged!(!value),
        child: toggle,
      ),
    );
  }
}
