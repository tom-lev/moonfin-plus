// Moonfin+: text sizes that change without a new build.
//
// The sizes live on the home server (tv-remote, GET :8097/plus/text.json), as multipliers of the app's own sizes:
//   {"allText": 1.0, "detailOverview": 1.3, "guideBoard": 1.4, "homeOverview": 1.0}
// The app reads them when it starts and every 10 seconds, and the screens that use them redraw on the spot. The page
// http://<server>:8097/plus/text has a slider for each. If the server can't be reached the last sizes read are kept
// (saved on the device), else the built-in defaults.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PlusTextSizes extends ChangeNotifier {
  PlusTextSizes._();
  static final instance = PlusTextSizes._();

  static const _defaults = {'allText': 1.0, 'detailOverview': 1.3, 'guideBoard': 1.4, 'homeOverview': 1.0};
  static const _cacheKey = 'plus_text_sizes';
  static const _every = Duration(seconds: 10); // a tiny file on the home network, so a slider change shows at once

  Map<String, double> _values = Map.of(_defaults);
  Timer? _timer;
  bool _started = false;

  /// Every text in the app, on top of the sizes below (they multiply).
  double get allText => _get('allText').clamp(0.7, 1.6);

  /// The overview, tagline and credits on a title's page.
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
    unawaited(_fetch());
    _timer = Timer.periodic(_every, (_) => unawaited(_fetch()));
  }

  Future<void> _loadCached() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_cacheKey);
      if (raw != null) _apply(jsonDecode(raw));
    } catch (_) {}
  }

  Future<void> _fetch() async {
    final host = _serverHost();
    if (host == null) {
      // Not signed in yet (the app is still starting): try again shortly rather than at the next 3-minute read.
      Timer(const Duration(seconds: 15), () => unawaited(_fetch()));
      return;
    }
    try {
      final res = await http.get(Uri.http('$host:8097', '/plus/text.json')).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return;
      final body = jsonDecode(res.body);
      if (_apply(body)) {
        unawaited(SharedPreferences.getInstance().then((p) => p.setString(_cacheKey, res.body)));
      }
    } catch (e) {
      debugPrint('[Moonfin+] text sizes: $e');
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

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
