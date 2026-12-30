// Moonfin+: a film's loading screen goes the moment its first picture is there. The app itself takes it down only when
// playback is reported as ready, more than a second later, and until then the film runs dimmed behind it.
//
// While the player opens the file the logo also stands still: the TV draws the turning logo and the film with the same
// weak graphics chip, and measured on it the first picture waited about 1.5 seconds for the app to get to draw.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:playback_core/playback_core.dart';

import '../util/platform_detection.dart';

/// False brings back the official timing.
bool get plusFilmStartEnabled => PlatformDetection.isTV;

/// Knows whether the item being started has its first picture. [frames] grows by one with every new stream's first
/// picture.
class PlusFilmStart {
  PlusFilmStart(this.frames, this.onPicture) {
    frames.addListener(_look);
  }

  final ValueListenable<int> frames;
  final VoidCallback onPicture;
  int? _before;
  bool _shown = false;

  bool get shown => plusFilmStartEnabled && _shown;

  String? _played;
  bool _fresh = true, _busy = false;

  /// Something new is being opened and has no picture yet. Not when the same film is only opened again (another sound
  /// track, a lost connection): its picture stays then.
  bool get waiting => plusFilmStartEnabled && _busy && _fresh && !_shown;

  /// The player has the file and works on its first picture.
  bool opening = false;

  void follow(PlaybackBringupState state) {
    _busy = state.phase.isInProgress;
    final id = state.itemId;
    if (state.phase == PlaybackBringupPhase.ready) {
      _played = id;
      _fresh = false;
    } else if (_busy && id != null) {
      _fresh = id != _played;
    }
    switch (state.phase) {
      case PlaybackBringupPhase.preparing:
      case PlaybackBringupPhase.stoppingPrevious:
      case PlaybackBringupPhase.resolving:
        _before = null;
        _shown = opening = false;
      case PlaybackBringupPhase.opening:
        _before = frames.value;
        _shown = false;
        opening = true;
      default:
        opening = opening && state.phase.isInProgress;
    }
  }

  void _look() {
    final before = _before;
    if (before == null || _shown || frames.value == before) return;
    _shown = true;
    onPicture();
  }

  void dispose() => frames.removeListener(_look);
}

/// [child] as it is, or standing still from its first moment.
class PlusStill extends StatelessWidget {
  const PlusStill({super.key, required this.still, required this.child});

  final bool still;
  final Widget child;

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: !still,
    // A new key starts the animation over, so it doesn't stop halfway through a turn.
    child: KeyedSubtree(key: ValueKey(still), child: child),
  );
}
