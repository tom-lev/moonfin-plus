// Moonfin+: "Save the moment" in the player's button row, in place of the playback information button: the last 30,
// 20 or 10 seconds of what's on go to Telegram as a video. The home server (clips, :8115) cuts them out of the file itself, with
// the chosen audio and subtitles, so playback isn't touched. The press asks how long, with 30 seconds
// first; when the server has an email address set up too, a row under it switches where it goes.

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
import 'quiet_note.dart';
import 'text_sizes.dart' show plusServerHost;

/// Whether the button takes the information button's place. False brings the information button back.
bool get plusSaveMomentEnabled => PlatformDetection.isTV && plusServerHost() != null;

const plusSaveMomentIcon = Icons.movie_creation_outlined;
const plusSaveMomentLabel = 'Save the moment';
const _lengths = [30, 20, 10];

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

/// [audioIndex] and [subtitleIndex] are the tracks playing right now; -1 = no subtitles, so the clip has none either.
/// Saves the moment at [position] in the film or episode [itemId], or of the channel [itemId], [behindLive] its live edge.
Future<void> plusSaveMoment(
  BuildContext context, {
  required String? itemId,
  Duration? position,
  Duration behindLive = Duration.zero,
  int? audioIndex,
  int? subtitleIndex,
}) async {
  if (itemId == null || itemId.isEmpty || _busy) return;
  _busy = true;
  // The work goes on without a sign; only its start and its end are said, small and short, so the film can go on.
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  void failed(String text) => PlusQuietNote.show(overlay, text, icon: Icons.error_outline, time: const Duration(seconds: 4));
  try {
    final targets = ((await _call('/targets'))['targets'] as List? ?? const []).cast<Map>();
    if (!context.mounted) return;
    final picked = await showFocusRestoringDialog<_Choice>(context: context, builder: (_) => _MomentDialog(targets));
    if (picked == null) return;
    PlusQuietNote.show(overlay, 'Saving…', icon: plusSaveMomentIcon);
    final res = await _call('/clip', {
      'itemId': itemId,
      'to': picked.to,
      'seconds': picked.seconds,
      if (position != null) 'positionMs': position.inMilliseconds,
      'behindMs': behindLive.inMilliseconds,
      'audioIndex': ?audioIndex,
      'subtitleIndex': ?subtitleIndex,
    });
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

typedef _Choice = ({int seconds, String to});

class _MomentDialog extends StatefulWidget {
  const _MomentDialog(this.targets);
  final List<Map> targets;

  @override
  State<_MomentDialog> createState() => _MomentDialogState();
}

class _MomentDialogState extends State<_MomentDialog> {
  int _target = 0;

  @override
  Widget build(BuildContext context) {
    final targets = widget.targets;
    final to = targets.isEmpty ? const {'id': 'telegram', 'name': 'Telegram'} : targets[_target];
    return Dialog(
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
          for (final seconds in _lengths)
            FocusableDialogRow(
              icon: plusSaveMomentIcon,
              label: 'Last $seconds seconds',
              autofocus: seconds == _lengths.first,
              onTap: () => Navigator.pop<_Choice>(context, (seconds: seconds, to: '${to['id']}')),
            ),
          if (targets.length > 1) ...[
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(vertical: 6),
              color: AppColorScheme.onSurface.withValues(alpha: 0.08),
            ),
            // OK here only switches; the length above is what sends.
            FocusableDialogRow(
              icon: to['id'] == 'email' ? Icons.mail_outline : Icons.send_outlined,
              label: 'Send to: ${to['name']}',
              onTap: () => setState(() => _target = (_target + 1) % targets.length),
            ),
          ],
        ]),
      ),
    );
  }
}
