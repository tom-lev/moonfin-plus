// Moonfin+: the channel the board stands on starts running on the home server before OK is pressed. A Tunarr channel
// nobody watches takes 5-7 seconds to start, and most of the wait for a channel is that. The server (plus-api, :8114)
// runs one channel at a time for this and lets it go after two minutes; channels from outside are left alone.

import 'dart:async';
import 'dart:convert';

import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';

import '../data/viewmodels/live_tv_guide_view_model.dart';
import 'text_sizes.dart' show plusServerHost;

/// False never starts a channel ahead.
bool get plusChannelWarmerEnabled => false; // off since 29/12/2026: channels are mostly passed over, not stood on

/// How long the board has to stand on a channel, so moving past one doesn't start it.
const plusWarmAfter = Duration(milliseconds: 500);

class PlusChannelWarmer {
  PlusChannelWarmer({Future<void> Function(GuideChannel channel)? start}) : _start = start ?? _ask;

  final Future<void> Function(GuideChannel channel) _start;
  Timer? _timer;
  String? _id;

  /// The board stands on [channel]. May be called on every build; [visible] is asked when the time comes.
  void stand(GuideChannel channel, {required bool Function() visible}) {
    if (channel.id == _id) return;
    _id = channel.id;
    _timer?.cancel();
    _timer = Timer(plusWarmAfter, () {
      if (visible()) unawaited(_start(channel));
    });
  }

  void dispose() => _timer?.cancel();

  static Future<void> _ask(GuideChannel channel) async {
    final host = plusServerHost();
    final token = GetIt.instance<MediaServerClient>().accessToken;
    if (host == null || token == null || channel.number == null) return;
    try {
      await http
          .post(
            Uri.http('$host:8114', '/channels/warm'),
            headers: {'Content-Type': 'application/json', 'X-Emby-Token': token},
            body: jsonEncode({'channel': channel.number, 'name': channel.name}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Only a head start: without it the channel opens as before.
    }
  }
}
