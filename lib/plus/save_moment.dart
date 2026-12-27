// Moonfin+: "Save the moment" in the player's button row, in place of the playback information button: the last 30
// seconds of what's on go to Telegram as a video. The home server (clips, :8115) cuts them out of the file itself, with
// the chosen audio and subtitles, so playback isn't touched. When the server has an email address set up too, the press
// asks where to, with Telegram first.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';

import '../ui/widgets/focusable_dialog_row.dart';
import '../ui/widgets/overlay_sheet.dart';
import '../util/platform_detection.dart';
import 'error_log.dart';
import 'text_sizes.dart' show plusServerHost;

/// Whether the button takes the information button's place. False brings the information button back.
bool get plusSaveMomentEnabled => PlatformDetection.isTV && plusServerHost() != null;

const plusSaveMomentIcon = Icons.movie_creation_outlined;
const plusSaveMomentLabel = 'Save the last 30 seconds';

bool _busy = false;

Future<Map<String, dynamic>> _call(String path, [Map<String, Object?>? body]) async {
  final uri = Uri.http('${plusServerHost()}:8115', path);
  final headers = {
    'Content-Type': 'application/json',
    'X-Emby-Token': GetIt.instance<MediaServerClient>().accessToken ?? '',
  };
  final res = await (body == null
          ? http.get(uri, headers: headers).timeout(const Duration(seconds: 6))
          : http.post(uri, headers: headers, body: jsonEncode(body)).timeout(const Duration(minutes: 3)));
  return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
}

/// Saves the moment at [position] in the film or episode [itemId], or of the channel [itemId], [behindLive] its live edge.
Future<void> plusSaveMoment(
  BuildContext context, {
  required String? itemId,
  Duration? position,
  Duration behindLive = Duration.zero,
}) async {
  if (itemId == null || itemId.isEmpty || _busy) return;
  _busy = true;
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text, {int seconds = 4}) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: Duration(seconds: seconds)));
  try {
    final targets = ((await _call('/targets'))['targets'] as List? ?? const []).cast<Map>();
    var to = 'telegram';
    if (targets.length > 1) {
      if (!context.mounted) return;
      final picked = await showFocusRestoringDialog<String>(context: context, builder: (_) => _Targets(targets));
      if (picked == null) return;
      to = picked;
    }
    say('Saving the moment…', seconds: 60);
    final res = await _call('/clip', {
      'itemId': itemId,
      'to': to,
      if (position != null) 'positionMs': position.inMilliseconds,
      'behindMs': behindLive.inMilliseconds,
    });
    say('${res['ok'] == true ? '🎬 ' : ''}${res['msg'] ?? 'Could not save the moment'}');
    if (res['ok'] != true) plusLog('save moment', StateError('${res['msg']}'));
  } catch (e) {
    plusLog('save moment', e);
    say('Could not save the moment');
  } finally {
    _busy = false;
  }
}

class _Targets extends StatelessWidget {
  const _Targets(this.targets);
  final List<Map> targets;

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          clipBehavior: Clip.antiAlias,
          constraints: const BoxConstraints(minWidth: 320, maxWidth: 400),
          decoration: BoxDecoration(
            color: AppColorScheme.surface.withValues(alpha: 0.95),
            borderRadius: AppRadius.circular(20),
            border: Border.fromBorderSide(ThemeRegistry.active.borders.chipBorder),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: Text(plusSaveMomentLabel,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColorScheme.onSurface)),
            ),
            for (final (i, t) in targets.indexed)
              FocusableDialogRow(
                icon: t['id'] == 'email' ? Icons.mail_outline : Icons.send_outlined,
                label: '${t['name']}',
                autofocus: i == 0,
                onTap: () => Navigator.pop(context, '${t['id']}'),
              ),
          ]),
        ),
      );
}
