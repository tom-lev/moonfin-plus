// Moonfin+: at home, the video comes straight over the home network. The app knows the server by its Tailscale address, which
// works everywhere, but then the TV has to decrypt every byte: more than a fifth of its processor, just when a video starts.
//
// The server says what its address at home is (tv-remote, GET :8097/plus/home; it can change). The app uses it only after that
// address answered as the very same Jellyfin server, asks again every few minutes, and only for the video and the pictures.
// If playing from it fails, the next attempt goes over Tailscale again; a picture that fails is fetched the old way at once.
//
// Pictures keep the name they are stored under (image_file_service.dart asks here last), so nothing is downloaded twice.
//
// After the TV slept the last answer is too old to trust, and the first film used to go over Tailscale while its
// connection was still waking up. So it asks as soon as the app is back, again within seconds while the network isn't up
// yet, and a film that starts before that gives the address it had half a second to prove itself.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http/http.dart' as http;

import '../util/platform_detection.dart';
import 'text_sizes.dart' show plusServerHost;

/// False sends everything over the address the app signed in with.
bool get plusHomeRouteEnabled => PlatformDetection.isTV;

class PlusHomeRoute {
  @visibleForTesting
  PlusHomeRoute({this.host = plusServerHost, http.Client? client, DateTime Function()? now})
    : _client = client ?? http.Client(),
      _now = now ?? DateTime.now;

  static final instance = PlusHomeRoute();

  static const _askEvery = Duration(minutes: 3), _askAgain = Duration(seconds: 5), _quick = Duration(milliseconds: 500), _goodFor = Duration(minutes: 8), _restAfterFailure = Duration(minutes: 15);

  final String? Function() host;
  final http.Client _client;
  final DateTime Function() _now;

  String? _home, _for;

  /// The last address that proved right, and the server it was.
  String? _last, _id;
  AppLifecycleListener? _app;
  Timer? _soon;
  Future<bool>? _proving;
  DateTime? _missed;
  int _misses = 0;
  DateTime? _confirmed, _asked, _failed;

  /// [url] at the server's home address, or as it is when that isn't known to work right now.
  String address(String url) {
    if (!plusHomeRouteEnabled) return url;
    unawaited(look());
    final uri = Uri.tryParse(url), server = host();
    final confirmed = _confirmed;
    if (uri == null || uri.scheme != 'http' || server == null || uri.host != server || _for != server) return url;
    if (_home == null || confirmed == null || _now().difference(confirmed) > _goodFor) return url;
    return url.replaceFirst('//$server', '//$_home');
  }

  /// [address], but an answer that got old in the TV's sleep is made sure of first.
  Future<String> addressNow(String url) async {
    final known = address(url), last = _last, id = _id, failed = _failed;
    if (known != url || !plusHomeRouteEnabled || last == null || id == null) return known;
    if (_for != host() || (failed != null && _now().difference(failed) < _restAfterFailure)) return known;
    // A screen full of pictures asks all at once: one question answers them all, and a no holds for a few seconds.
    final missed = _missed;
    if (missed != null && _now().difference(missed) < _askAgain) return known;
    final right = await (_proving ??= _serverId(last, _quick).then((found) => found == id).whenComplete(() => _proving = null));
    if (!right) {
      _missed = _now();
      return known;
    }
    _missed = null;
    _home = last;
    _confirmed = _now();
    return address(url);
  }

  /// A picture didn't come from the home address: it has to prove itself again before the next one.
  void doubt() => _confirmed = null;

  /// Asks again whenever the app comes back to the screen. Safe to call more than once.
  void followApp() => _app ??= AppLifecycleListener(onResume: () {
    _asked = _missed = null;
    _misses = 0;
    unawaited(look());
  });

  bool isHome(String? url) => _home != null && url != null && Uri.tryParse(url)?.host == _home;

  /// Playing from the home address didn't work: it isn't used for a while.
  void failed() {
    _home = null;
    _failed = _now();
  }

  /// Finds the home address, or makes sure it still answers. Cheap to call often.
  Future<void> look() async {
    final server = host(), now = _now(), asked = _asked, failed = _failed;
    if (!plusHomeRouteEnabled || server == null || server.startsWith('10.') || server.startsWith('192.168.')) return;
    if (asked != null && _for == server && now.difference(asked) < (_home == null ? _askAgain : _askEvery)) return;
    if (failed != null && now.difference(failed) < _restAfterFailure) return;
    if (_for != server) _home = _last = _id = null;
    _asked = now;
    _for = server;
    try {
      final id = await _serverId(server, const Duration(seconds: 5));
      final res = await _client.get(Uri.http('$server:8097', '/plus/home')).timeout(const Duration(seconds: 5));
      final ips = ((jsonDecode(res.body) as Map)['ips'] as List).cast<String>();
      for (final ip in ips) {
        if (id != null && await _serverId(ip, const Duration(seconds: 1)) == id) {
          _home = _last = ip;
          _id = id;
          _confirmed = _now();
          _misses = 0;
          return;
        }
      }
      _home = null;
    } catch (_) {
      // Not at home, or the server's page is down: the address it signed in with stays.
      _home = null;
    }
    // Right after the TV wakes the network may not be up. A few tries, then it's left to the next regular call.
    if (_app != null && ++_misses <= 5) {
      _soon?.cancel();
      _soon = Timer(_askAgain, () => unawaited(look()));
    }
  }

  Future<String?> _serverId(String address, Duration wait) async {
    try {
      final res = await _client.get(Uri.http('$address:8096', '/System/Info/Public')).timeout(wait);
      final id = (jsonDecode(res.body) as Map)['Id'];
      return id is String && id.isNotEmpty ? id : null;
    } catch (_) {
      return null;
    }
  }
}
