// Moonfin+: "Save the moment" in the player's button row, in place of the playback information button: a part of the
// last two minutes goes out as a video. The home server (clips, :8115) cuts it out of the file itself, with the chosen
// audio and subtitles. The press opens the chooser (clip_chooser.dart) with the last 30 seconds chosen.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';

import '../util/platform_detection.dart';
import 'clip_chooser.dart';
import 'error_log.dart';
import 'quiet_note.dart';
import 'text_sizes.dart' show plusServerHost;

/// Whether the button takes the information button's place. False brings the information button back.
bool get plusSaveMomentEnabled => PlatformDetection.isTV && plusServerHost() != null;

const plusSaveMomentIcon = Icons.movie_creation_outlined;
const plusSaveMomentLabel = 'Save the moment';

bool _busy = false;

Future<Map<String, dynamic>> _call(String path, {Map<String, Object?>? body, Map<String, String>? query, Duration wait = const Duration(minutes: 12)}) async {
  final uri = Uri.http('${plusServerHost()}:8115', path, query);
  final headers = {
    'Content-Type': 'application/json',
    'X-Emby-Token': GetIt.instance<MediaServerClient>().accessToken ?? '',
  };
  final res = await (body == null
          ? http.get(uri, headers: headers).timeout(const Duration(seconds: 6))
          : http.post(uri, headers: headers, body: jsonEncode(body)).timeout(wait));
  return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
}

/// [audioIndex] and [subtitleIndex] are the tracks playing right now; -1 = no subtitles, so the clip has none either.
/// A moment before [position] in the film or episode [itemId], or of the channel [itemId], [behindLive] its live edge.
/// [player] lets the chosen part be played first; without it (a channel) there is no such button.
Future<void> plusSaveMoment(
  BuildContext context, {
  required String? itemId,
  Duration? position,
  Duration behindLive = Duration.zero,
  int? audioIndex,
  int? subtitleIndex,
  PlusClipPlayer? player,
}) async {
  if (itemId == null || itemId.isEmpty || _busy) return;
  _busy = true;
  // The work goes on without a sign; only its start and its end are said, small and short, so the film can go on.
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  void failed(String text) => PlusQuietNote.show(overlay, text, icon: Icons.error_outline, time: const Duration(seconds: 4));
  try {
    final opened = await _call('/chooser', wait: const Duration(seconds: 20), body: {
      'itemId': itemId,
      if (position != null) 'positionMs': position.inMilliseconds,
      'behindMs': behindLive.inMilliseconds,
      'audioIndex': ?audioIndex,
      'subtitleIndex': ?subtitleIndex,
    });
    if (opened['ok'] != true) {
      plusLog('save moment', StateError('${opened['msg']}'));
      return failed('${opened['msg'] ?? 'Could not save the moment'}');
    }
    if (!context.mounted) return;
    final window = PlusClipWindow.of(opened), host = plusServerHost();
    final picked = await plusChooseClip(
      context,
      window: window,
      player: player,
      pictures: () async => PlusClipPictures.of(await _call('/chooser/state', query: {'id': window.id})),
      image: (kind, n) => NetworkImage('${Uri.http('$host:8115', '/chooser/$kind', {'id': window.id, kind == 'strip' ? 'n' : 't': '$n'})}'),
    );
    if (picked == null) return;
    PlusQuietNote.show(overlay, picked.picture ? 'Sending…' : 'Saving…', icon: picked.picture ? Icons.image_outlined : plusSaveMomentIcon);
    final res = picked.picture
        ? await _call('/picture', body: {'chooser': picked.id, 'at': picked.start, 'to': picked.to})
        : await _call('/clip', body: {'chooser': picked.id, 'start': picked.start, 'end': picked.end, 'to': picked.to});
    if (res['ok'] == true) {
      PlusQuietNote.show(overlay, '${res['msg'] ?? 'Sent'}', icon: Icons.check);
    } else {
      failed('${res['msg'] ?? 'Could not save the moment'}');
      plusLog('save moment', StateError('${res['msg']}'));
    }
  } catch (e) {
    plusLog('save moment', e);
    failed('Could not save the moment');
  } finally {
    _busy = false;
  }
}
