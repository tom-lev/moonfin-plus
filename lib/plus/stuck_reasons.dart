// Moonfin+: why an approved request isn't downloading, on its card in Seerr's Requests screen.
//
// The home server's request-watch checks every stuck request (approved, nothing in the Sonarr/Radarr queue, no files)
// with an interactive search and writes the reason to http://<server>:8099/watch/stuck.json, e.g. "Only lower
// quality than the profile (16 found, best 16 seeders)" or "Season 17 isn't in Sonarr". The official screen only
// knows "Searching" / "Not found yet"; this adds the why, in the line under the status.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/services/seerr/seerr_api_models.dart';
import 'error_log.dart';
import 'text_sizes.dart' show plusServerHost;

class PlusStuckReasons extends ChangeNotifier {
  PlusStuckReasons._();
  static final instance = PlusStuckReasons._();

  Map<String, String> _reasons = const {};
  DateTime? _readAt;
  bool _reading = false;

  /// The reason [request] is stuck, or null. Reads the server's list when it is older than a minute; listeners are
  /// told when it arrives.
  String? reasonFor(SeerrRequest request) {
    _refresh();
    final tmdbId = request.media?.tmdbId;
    if (tmdbId == null) return null;
    return _reasons['${request.type}:$tmdbId'];
  }

  void _refresh() {
    final now = DateTime.now();
    if (_reading || (_readAt != null && now.difference(_readAt!) < const Duration(minutes: 1))) return;
    final host = plusServerHost();
    if (host == null) return;
    _reading = true;
    _readAt = now;
    unawaited(() async {
      try {
        final res = await http.get(Uri.http('$host:8099', '/watch/stuck.json')).timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) return;
        final items = (jsonDecode(res.body) as Map)['items'] as List? ?? const [];
        final next = <String, String>{
          for (final i in items.whereType<Map>())
            if (i['tmdbId'] != null && i['reason'] is String) '${i['type']}:${i['tmdbId']}': i['reason'] as String,
        };
        if (!mapEquals(next, _reasons)) {
          _reasons = next;
          notifyListeners();
        }
      } catch (e) {
        plusLog('stuck reasons', e);
      } finally {
        _reading = false;
      }
    }());
  }
}
