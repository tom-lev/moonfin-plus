// Moonfin+: text sizes that change without a new build.
//
// The sizes live on the home server (tv-remote, GET :8097/plus/text.json), as multipliers of the app's own sizes:
//   {"homeScreen": 1.0, "libraryPage": 1.0, "detailPage": 1.0, "detailOverview": 1.3, "guideBoard": 1.4, ...}
// An area size (homeScreen, libraryPage, detailPage, player) sizes the area's text that has no size of its own; a
// single-text size (homeRowTitles, detailOverview, guidePrograms, playerTitle, ...) sizes only that text and is
// not multiplied by its area's size (see [PlusOwnTextSize]).
// The app reads them when it starts and then waits at the server for the next save, and the screens that use them redraw on the spot. The page
// http://<server>:8097/plus/text has a slider for each. If the server can't be reached the last sizes read are kept
// (saved on the device), else the built-in defaults.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'error_log.dart';
import 'home_route.dart';

class PlusTextSizes extends ChangeNotifier {
  PlusTextSizes._();
  static final instance = PlusTextSizes._();

  static const _defaults = {
    'homeScreen': 1.0,
    'homeCardNames': 1.0,
    'homeRowTitles': 1.0,
    'homePanel': 1.0,
    'homePanelInfo': 1.0,
    'homeOverview': 1.0,
    'libraryPage': 1.0,
    'libraryCardNames': 1.0,
    'libraryInfo': 1.0,
    'libraryTitle': 1.0,
    'libraryDetails': 1.0,
    'libraryOverview': 1.0,
    'detailPage': 1.0,
    'detailTitle': 1.0,
    'detailInfo': 1.0,
    'detailOverview': 1.3,
    'detailCredits': 1.0,
    'guideBoard': 1.4,
    'guideTitle': 1.4,
    'guideOverview': 1.4,
    'guideChannels': 1.4,
    'guidePrograms': 1.4,
    'player': 1.0,
    'playerTitle': 1.0,
    'playerTimes': 1.0,
    'playerDescription': 1.0,
    // Not text sizes: the look of things Moonfin+ added, set from the same page (see [_limits]).
    'cardTilt': 1.0,
    'cardShadow': 1.0,
    'cardShine': 1.0,
    'pageZoom': 1.0,
    'detailOverviewLines': 8.0,
    'navSounds': 1.0,
    'castStrip': 1.0,
  };

  /// The range of each value that isn't a text size (0 turns an effect off); text sizes are 0.6-2.5.
  static const _limits = {
    'cardTilt': (0.0, 2.0),
    'cardShadow': (0.0, 2.0),
    'cardShine': (0.0, 2.0),
    'pageZoom': (0.0, 2.0),
    'detailOverviewLines': (3.0, 12.0),
    'navSounds': (0.0, 2.0),
    'castStrip': (0.6, 1.5),
  };
  /// The area each single-text size was part of before it had its own.
  static const _parents = {
    'homeCardNames': 'homeScreen',
    'homeRowTitles': 'homeScreen',
    'homePanel': 'homeScreen',
    'libraryCardNames': 'libraryPage',
    'libraryInfo': 'libraryPage',
    'libraryTitle': 'libraryInfo',
    'libraryDetails': 'libraryInfo',
    'libraryOverview': 'libraryInfo',
    'homePanelInfo': 'homePanel',
    'detailTitle': 'detailPage',
    'detailInfo': 'detailPage',
    'detailCredits': 'detailOverview',
    'guideTitle': 'guideBoard',
    'guideOverview': 'guideBoard',
    'guideChannels': 'guideBoard',
    'guidePrograms': 'guideBoard',
    'playerTitle': 'player',
    'playerTimes': 'player',
    'playerDescription': 'player',
  };
  static const _cacheKey = 'plus_text_sizes';

  Map<String, double> _values = Map.of(_defaults);
  int _changes = 0; // counts size changes, so code that measures with [ownScaler] redraws on one
  bool _started = false;
  int _version = 0;

  /// A whole screen area's text (see [PlusTextScale]): homeScreen, libraryPage, detailPage, player.
  double area(String key) => _get(key);

  /// The overview and tagline on a title's page.
  double get detailOverview => _get('detailOverview');

  /// The rest of the text on the Live TV guide board (times, labels, the clock).
  double get guideBoard => _get('guideBoard');

  /// The size key of the names under the posters in the area around [context] (homeCardNames, libraryCardNames), or
  /// null where they have none.
  static String? cardNamesKey(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PlusBaseTextScale>()?.cardNames;

  /// Any size by its key (see [_defaults]).
  double size(String key) => _get(key);

  /// The text scale for one kind of text with its own size ([PlusOwnTextSize]), for code that measures that text.
  TextScaler ownScaler(BuildContext context, String key) {
    final base = context.dependOnInheritedWidgetOfExactType<_PlusBaseTextScale>()?.base ??
        MediaQuery.textScalerOf(context).scale(1);
    return TextScaler.linear(base * _get(key));
  }

  /// The overview in the panel under a Home row.
  double get homeOverview => _get('homeOverview');

  double _get(String key) {
    final (lo, hi) = _limits[key] ?? (0.6, 2.5);
    return (_values[key] ?? _defaults[key]!).clamp(lo, hi);
  }

  /// Starts reading the sizes; safe to call from every screen that uses them.
  void ensureStarted() {
    if (_started) return;
    _started = true;
    // It asks again and again for as long as the app runs, which a widget test counts as something left behind.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    unawaited(_loadCached());
    unawaited(_listen());
  }

  Future<void> _loadCached() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_cacheKey);
      if (raw != null) _apply(jsonDecode(raw));
    } catch (_) {}
  }

  /// Reads the sizes, then keeps one request waiting at the server (:8097/plus/text/wait). The server answers it the
  /// moment the sizes are saved (the Save button on the sliders page), or after about a minute with nothing new, and
  /// the app asks again. So a change shows at once, with about one request a minute while nothing changes.
  Future<void> _listen() async {
    PlusHomeRoute.instance.followApp();
    final client = http.Client();
    var first = true;
    while (true) {
      final host = plusServerHost();
      if (host == null) {
        // Not signed in yet (the app is still starting).
        await Future<void>.delayed(const Duration(seconds: 15));
        continue;
      }
      unawaited(PlusHomeRoute.instance.look()); // keeps the server's home address known, so a video never waits for it
      try {
        final uri = first
            ? Uri.http('$host:8097', '/plus/text.json')
            : Uri.http('$host:8097', '/plus/text/wait', {'v': '$_version'});
        final res = await client.get(uri).timeout(const Duration(seconds: 75));
        if (res.statusCode != 200) throw StateError('HTTP ${res.statusCode}');
        final body = jsonDecode(res.body);
        if (body is Map && body['version'] is num) _version = (body['version'] as num).toInt();
        if (_apply(body)) {
          unawaited(SharedPreferences.getInstance().then((p) => p.setString(_cacheKey, res.body)));
        }
        first = false;
      } catch (e) {
        // The TV sleeping through a wait looks like a timeout, and there's nothing wrong then.
        if (first || e is! TimeoutException) plusLog('text sizes', e);
        first = true;
        await Future<void>.delayed(const Duration(seconds: 30)); // server away: try again calmly
      }
    }
  }

  bool _apply(Object? json) {
    if (json is! Map) return false;
    final next = Map.of(_defaults);
    for (final key in _defaults.keys) {
      final v = json[key] ?? json[_parents[key]]; // a size the server doesn't know yet starts at its area's
      if (v is num && (v > 0 || (v == 0 && _limits.containsKey(key)))) next[key] = v.toDouble();
    }
    if (mapEquals(next, _values)) return true;
    _values = next;
    _changes++;
    notifyListeners();
    return true;
  }

}

/// The home server's address: the host of the media server the app is signed in to (null while not signed in).
String? plusServerHost() {
  if (!GetIt.instance.isRegistered<MediaServerClient>()) return null;
  try {
    final host = Uri.parse(GetIt.instance<MediaServerClient>().baseUrl).host;
    return host.isEmpty ? null : host;
  } catch (_) {
    return null;
  }
}

/// Scales all text of a screen area by its server size. The area's own layout reads the same text scale, so its
/// rows, grids and cards grow together with the text instead of the text spilling out of them.
class PlusTextScale extends StatelessWidget {
  const PlusTextScale({super.key, required this.area, required this.child});

  /// homeScreen, libraryPage, detailPage or player.
  final String area;

  /// The areas whose names under the posters have a size of their own.
  static const _cardNames = {'homeScreen': 'homeCardNames', 'libraryPage': 'libraryCardNames'};
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlusTextSizes.instance..ensureStarted(),
      child: child,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final base = media.textScaler.scale(1);
        return _PlusBaseTextScale(
          base: base,
          changes: PlusTextSizes.instance._changes,
          cardNames: _cardNames[area],
          child: MediaQuery(
            data: media.copyWith(
              textScaler: TextScaler.linear(base * PlusTextSizes.instance.area(area)),
            ),
            child: child!,
          ),
        );
      },
    );
  }
}

/// The device's own text scale, before a [PlusTextScale] area size was applied.
class _PlusBaseTextScale extends InheritedWidget {
  const _PlusBaseTextScale({required this.base, required this.changes, this.cardNames, required super.child});

  final double base;
  final int changes;
  final String? cardNames;

  @override
  bool updateShouldNotify(_PlusBaseTextScale old) => old.base != base || old.changes != changes;
}

/// Sizes one kind of text (e.g. 'detailOverview') by its own server size only: the area size around it
/// ([PlusTextScale]) is taken off, so each slider on the page moves just its own text.
class PlusOwnTextSize extends StatelessWidget {
  const PlusOwnTextSize({super.key, required this.size, required this.child});

  /// A key of [PlusTextSizes], e.g. detailTitle, detailInfo, detailOverview, detailCredits, homeOverview.
  final String size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlusTextSizes.instance..ensureStarted(),
      child: child,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: PlusTextSizes.instance.ownScaler(context, size)),
          child: child!,
        );
      },
    );
  }
}

/// Lays its child out at its full height but takes [by] less room in the layout around it, so text that grew with its
/// own size doesn't make its box (a row, a card) grow: the extra height draws over the space below it, or above it
/// with [up]. A negative [by] takes that much more room.
class PlusOverflow extends SingleChildRenderObjectWidget {
  const PlusOverflow({super.key, required this.by, this.up = false, super.child});

  final double by;
  final bool up;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPlusOverflow(by, up);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderPlusOverflow)
    ..by = by
    ..up = up;
}

class _RenderPlusOverflow extends RenderProxyBox {
  _RenderPlusOverflow(this._by, this._up);

  double _by;
  set by(double v) {
    if (v == _by) return;
    _by = v;
    markNeedsLayout();
  }

  bool _up;
  set up(bool v) {
    if (v == _up) return;
    _up = v;
    markNeedsLayout();
  }

  Offset get _shift => Offset(0, _up ? -_by : 0);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints.copyWith(minHeight: 0, maxHeight: double.infinity), parentUsesSize: true);
    size = constraints.constrain(Size(child.size.width, (child.size.height - _by).clamp(0.0, double.infinity)));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child != null) context.paintChild(child!, offset + _shift);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: _shift,
      position: position,
      hitTest: (result, transformed) => child.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.translateByDouble(0, _shift.dy, 0, 1);
}
