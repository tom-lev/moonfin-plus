// Moonfin+: problems our own code handles quietly (a service that didn't answer, an unexpected reply) go to the home
// server's error log (plus-api, POST :8114/log), so they get fixed before anyone runs into them. Uncaught errors don't
// need this: the official crash reports already reach the server, and plus-api collects them too.
//
// Only to the home server, each problem once per run, and never in the way: a failed send is dropped.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';

import '../data/services/log_service.dart';
import 'text_sizes.dart' show plusServerHost;

final _sent = <String>{};
const _maxPerRun = 20;

/// Logs [error] from the feature [where] (e.g. 'delete', 'guide').
void plusLog(String where, Object error) {
  debugPrint('[Moonfin+] $where: $error');
  if (_sent.length >= _maxPerRun || !_sent.add('$where ${error.runtimeType}')) return;
  unawaited(_send(where, error));
}

Future<void> _send(String where, Object error) async {
  try {
    final host = plusServerHost();
    final token = GetIt.instance<MediaServerClient>().accessToken;
    if (host == null || token == null || token.isEmpty) return;
    // The same cleaning the crash reports get: no addresses, keys or names.
    final text = GetIt.instance.isRegistered<LogService>()
        ? GetIt.instance<LogService>().redact('$error')
        : '${error.runtimeType}';
    await http
        .post(
          Uri.http('$host:8114', '/log'),
          headers: {'Content-Type': 'application/json', 'X-Emby-Token': token},
          body: jsonEncode({
            'where': where,
            'error': text,
            if (GetIt.instance.isRegistered<DeviceInfo>()) 'version': GetIt.instance<DeviceInfo>().appVersion,
          }),
        )
        .timeout(const Duration(seconds: 10));
  } catch (_) {
    // The log must never become a problem of its own.
  }
}
