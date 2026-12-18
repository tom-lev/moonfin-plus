// Moonfin+: delete a movie, show, season or episode through Radarr/Sonarr instead of Jellyfin.
//
// On the home server Jellyfin mounts the media read-only, so its own delete fails with "internal error".
// The server's plus-delete service (http://<server>:8112/delete) checks the app's Jellyfin token, finds the
// item in Radarr/Sonarr by its path, moves the files to the arr recycle bin (7 days) and stops monitoring it
// so it won't download again. Jellyfin is told about the removal.
//
// Other item types (music, recordings, collections...) and an unreachable service fall back to the official
// Jellyfin delete.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';

import 'text_sizes.dart' show plusServerHost;

/// What the server answered.
sealed class PlusArrDeleteResult {
  const PlusArrDeleteResult();
}

/// Deleted (or the delete is running on the server).
class PlusArrDeleted extends PlusArrDeleteResult {
  const PlusArrDeleted();
}

/// Not something Radarr/Sonarr manage, or no service: use the official delete.
class PlusArrNotHandled extends PlusArrDeleteResult {
  const PlusArrNotHandled();
}

/// The service refused; [message] is short text safe to show.
class PlusArrDeleteFailed extends PlusArrDeleteResult {
  final int statusCode;
  final String message;
  const PlusArrDeleteFailed(this.statusCode, this.message);
}

Future<PlusArrDeleteResult> plusArrDelete(MediaServerClient client, String itemId) async {
  final host = plusServerHost();
  final token = client.accessToken;
  if (host == null || token == null || token.isEmpty) return const PlusArrNotHandled();
  try {
    final res = await http
        .post(
          Uri.http('$host:8112', '/delete'),
          headers: {'Content-Type': 'application/json', 'X-Emby-Token': token},
          body: jsonEncode({'itemId': itemId}),
        )
        .timeout(const Duration(seconds: 30));
    final body = jsonDecode(res.body);
    if (res.statusCode == 200) return const PlusArrDeleted();
    if (body is Map && body['notManaged'] == true) return const PlusArrNotHandled();
    final error = body is Map ? body['error'] : null;
    return PlusArrDeleteFailed(res.statusCode, error is String ? error : 'Server error ${res.statusCode}');
  } catch (e) {
    debugPrint('[Moonfin+] arr delete unreachable: $e');
    return const PlusArrNotHandled();
  }
}
