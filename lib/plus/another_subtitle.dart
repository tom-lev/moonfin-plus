// Moonfin+: "These subtitles don't fit" in the player's subtitle list. The home server (plus-api, POST
// :8114/subtitles/replace) puts another one in place of the one that shows (never the same again), moves it to the
// speech, and keeps the old one if nothing else is found. That takes a minute or a few, so the video just goes on, and
// the new lines come in by themselves.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../playback/subtitle_cue_loader.dart';
import '../util/platform_detection.dart';
import 'error_log.dart';
import 'plus_choice_dialog.dart';
import 'quiet_note.dart';
import 'text_sizes.dart' show plusServerHost;

const plusAnotherSubtitleIcon = Icons.find_replace;
const plusAnotherSubtitleLabel = "These subtitles don't fit";

/// Whether the server can replace this track: a text file of its own beside the video, in Hebrew or English.
bool plusReplaceableSubtitle(Map<String, dynamic>? stream) =>
    stream != null &&
    stream['IsExternal'] == true &&
    const {'srt', 'subrip'}.contains('${stream['Codec']}'.toLowerCase()) &&
    const {'heb', 'he', 'eng', 'en'}.contains('${stream['Language']}'.toLowerCase());

/// The track the row is about, or null when there should be no row.
int? plusAnotherSubtitleTarget(PlaybackManager manager, List<Map<String, dynamic>> streams) {
  if (!PlatformDetection.isTV || plusServerHost() == null) return null;
  final item = manager.queueService.currentItem;
  if (item is! AggregatedItem || (item.type != 'Movie' && item.type != 'Episode')) return null;
  final index = manager.subtitleStreamIndex;
  if (index == null || index < 0) return null;
  return plusReplaceableSubtitle(streams.where((s) => s['Index'] == index).firstOrNull) ? index : null;
}

bool _busy = false;

Future<void> plusAnotherSubtitle(
  BuildContext context, {
  required PlaybackManager manager,
  required int index,
  required Future<bool> Function(String label, FutureOr<void> Function() action) mutate,
  VoidCallback? onSubtitlesChanged,
}) async {
  final item = manager.queueService.currentItem;
  if (item is! AggregatedItem) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  void say(String text, {IconData icon = plusAnotherSubtitleIcon, int seconds = 4}) =>
      PlusQuietNote.show(overlay, text, icon: icon, time: Duration(seconds: seconds));
  if (_busy) return say('Still looking for other subtitles');
  _busy = true;
  try {
    final yes = await plusChoose<bool>(
      context,
      title: 'Look for other subtitles?',
      text: 'It takes a minute or a few. Keep watching, they come in by themselves.',
      choices: const [(true, plusAnotherSubtitleIcon, 'Find others'), (false, Icons.close, 'Cancel')],
    );
    if (yes != true) return;
    say('Looking for other subtitles');
    final raw = await http
        .post(
          Uri.http('${plusServerHost()}:8114', '/subtitles/replace'),
          headers: {
            'Content-Type': 'application/json',
            'X-Emby-Token': GetIt.instance<MediaServerClient>().accessToken ?? '',
          },
          body: jsonEncode({'itemId': item.id, 'streamIndex': index}),
        )
        .timeout(const Duration(minutes: 14));
    final res = jsonDecode(utf8.decode(raw.bodyBytes)) as Map<String, dynamic>;
    if (res['ok'] != true) return say('${res['message'] ?? res['error'] ?? 'Could not look for other subtitles'}');
    SubtitleCueLoader.forget();
    // Another title, or another track, was chosen meanwhile: the new file waits there for the next time.
    final now = manager.queueService.currentItem;
    if (now is! AggregatedItem || now.id != item.id || manager.subtitleStreamIndex != index) return;
    final fresh = res['streamIndex'] is int ? res['streamIndex'] as int : index;
    final ran = await mutate(
      'another_subtitle_$fresh',
      () => manager.changeSubtitleTrack(fresh, userInitiated: false, refreshStreams: true),
    );
    if (ran) onSubtitlesChanged?.call();
    say(ran ? 'Other subtitles are on' : 'Other subtitles were found, choose them in the list', icon: Icons.check);
  } catch (e) {
    plusLog('another subtitle', e);
    say('Could not look for other subtitles');
  } finally {
    _busy = false;
  }
}
