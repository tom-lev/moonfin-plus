// Moonfin+: at home, the video comes straight over the home network. The app knows the server by its Tailscale address, which
// works everywhere, but then the TV has to decrypt every byte: more than a fifth of its processor, just when a video starts.
//
// The server says what its address at home is (tv-remote, GET :8097/plus/home; it can change). The app uses it only after that
// address answered as the very same Jellyfin server, asks again every few minutes, and only for the video itself. If playing
// from it fails, the next attempt goes over Tailscale again.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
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

  static const _askEvery = Duration(minutes: 3), _goodFor = Duration(minutes: 8), _restAfterFailure = Duration(minutes: 15);

  final String? Function() host;
  final http.Client _client;
  final DateTime Function() _now;

  String? _home, _for;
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
    if (asked != null && _for == server && now.difference(asked) < _askEvery) return;
    if (failed != null && now.difference(failed) < _restAfterFailure) return;
    if (_for != server) _home = null;
    _asked = now;
    _for = server;
    try {
      final id = await _serverId(server, const Duration(seconds: 5));
      final res = await _client.get(Uri.http('$server:8097', '/plus/home')).timeout(const Duration(seconds: 5));
      final ips = ((jsonDecode(res.body) as Map)['ips'] as List).cast<String>();
      for (final ip in ips) {
        if (id != null && await _serverId(ip, const Duration(seconds: 1)) == id) {
          _home = ip;
          _confirmed = _now();
          return;
        }
      }
      _home = null;
    } catch (_) {
      // Not at home, or the server's page is down: the address it signed in with stays.
      _home = null;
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
