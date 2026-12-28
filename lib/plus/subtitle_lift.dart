// Moonfin+: while the player's controls are up, the subtitles stand above them instead of behind them, and go back to
// their own place when the controls go. Only subtitles the player draws itself: ones that are pictures (PGS), styled
// ASS ones, and the ones burned into the home server's channels are part of the picture and stay.

import '../util/platform_detection.dart';

/// False leaves the subtitles where they are, controls or not.
bool get plusSubtitleLiftEnabled => PlatformDetection.isTV;

/// A little air between the controls and the lowest line, as a part of the screen's height.
const _air = 0.015;

/// Where the subtitles' lower edge belongs, as a part of the screen's height: [own] is the viewer's setting,
/// [controls] the height the controls cover from the bottom (0 when they are hidden).
double plusSubtitleOffset(double own, {required double controls, required double screen}) {
  if (controls <= 0 || screen <= 0) return own;
  final above = (controls / screen + _air).clamp(0.0, 0.5);
  return above > own ? above : own;
}
