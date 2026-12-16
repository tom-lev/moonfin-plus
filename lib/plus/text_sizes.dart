// Moonfin+: text sizes that change without a new build.
//
// The sizes live on the home server (tv-remote, GET :8097/plus/text.json), as multipliers of the app's own sizes:
//   {"homeScreen": 1.0, "libraryPage": 1.0, "detailPage": 1.0, "detailOverview": 1.3, "guideBoard": 1.4, ...}
// An area size (homeScreen, libraryPage, detailPage, player) sizes the area's text that has no size of its own; a
// single-text size (homeOverview, detailTitle, detailInfo, detailOverview, detailCredits) sizes only that text and is
// not multiplied by its area's size (see [PlusOwnTextSize]).
// The app reads them when it starts and then waits at the server for the next save, and the screens that use them redraw on the spot. The page
// http://<server>:8097/plus/text has a slider for each. If the server can't be reached the last sizes read are kept
// (saved on the device), else the built-in defaults.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PlusTextSizes extends ChangeNotifier {
  PlusTextSizes._();
  static final instance = PlusTextSizes._();

  static const _defaults = {
    'homeScreen': 1.0,
    'homeOverview': 1.0,
    'libraryPage': 1.0,
    'detailPage': 1.0,
    'detailTitle': 1.0,
    'detailInfo': 1.0,
    'detailOverview': 1.3,
    'detailCredits': 1.0,
    'guideBoard': 1.4,
    'player': 1.0,
  };
  static const _cacheKey = 'plus_text_sizes';

  Map<String, double> _values = Map.of(_defaults);
  bool _started = false;
  int _version = 0;

  /// A whole screen area's text (see [PlusTextScale]): homeScreen, libraryPage, detailPage, player.
  double area(String key) => _get(key);

  /// The overview and tagline on a title's page.
  double get detailOverview => _get('detailOverview');

  /// All text on the Live TV guide board.
  double get guideBoard => _get('guideBoard');

  /// The overview in the panel under a Home row.
  double get homeOverview => _get('homeOverview');

  double _get(String key) => (_values[key] ?? _defaults[key]!).clamp(0.6, 2.5);

  /// Starts reading the sizes; safe to call from every screen that uses them.
  void ensureStarted() {
    if (_started) return;
    _started = true;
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
    final client = http.Client();
    var first = true;
    while (true) {
      final host = _serverHost();
      if (host == null) {
        // Not signed in yet (the app is still starting).
        await Future<void>.delayed(const Duration(seconds: 15));
        continue;
      }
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
        debugPrint('[Moonfin+] text sizes: $e');
        first = true;
        await Future<void>.delayed(const Duration(seconds: 30)); // server away: try again calmly
      }
    }
  }

  /// The home server's address: the host of the media server the app is signed in to.
  String? _serverHost() {
    if (!GetIt.instance.isRegistered<MediaServerClient>()) return null;
    try {
      final host = Uri.parse(GetIt.instance<MediaServerClient>().baseUrl).host;
      return host.isEmpty ? null : host;
    } catch (_) {
      return null;
    }
  }

  bool _apply(Object? json) {
    if (json is! Map) return false;
    final next = Map.of(_defaults);
    for (final key in _defaults.keys) {
      final v = json[key];
      if (v is num && v > 0) next[key] = v.toDouble();
    }
    if (mapEquals(next, _values)) return true;
    _values = next;
    notifyListeners();
    return true;
  }

}

/// Scales all text of a screen area by its server size. The area's own layout reads the same text scale, so its
/// rows, grids and cards grow together with the text instead of the text spilling out of them.
class PlusTextScale extends StatelessWidget {
  const PlusTextScale({super.key, required this.area, required this.child});

  /// homeScreen, libraryPage, detailPage or player.
  final String area;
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
  const _PlusBaseTextScale({required this.base, required super.child});

  final double base;

  @override
  bool updateShouldNotify(_PlusBaseTextScale old) => old.base != base;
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
        final media = MediaQuery.of(context);
        final base = context.dependOnInheritedWidgetOfExactType<_PlusBaseTextScale>()?.base ?? media.textScaler.scale(1);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(base * PlusTextSizes.instance._get(size))),
          child: child!,
        );
      },
    );
  }
}
