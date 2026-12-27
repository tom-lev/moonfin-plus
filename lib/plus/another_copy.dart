// Moonfin+: "Get another copy" for a movie or an episode whose file is bad (damaged, wrong language, poor picture). The
// home server (plus-delete, POST :8112/replace) looks for another release at least as good and downloads it; the copy on
// disk stays until the new one takes its place. Telegram says when it will be ready.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../ui/widgets/focus/context_action.dart';
import 'error_log.dart';
import 'plus_choice_dialog.dart';
import 'text_sizes.dart' show plusServerHost;

const plusAnotherCopyIcon = Icons.find_replace;
const plusAnotherCopyLabel = 'Get another copy';

bool plusCanReplace(AggregatedItem item) =>
    (item.type == 'Movie' || item.type == 'Episode') && item.serverId != 'seerr' && plusServerHost() != null;

ItemContextAction? plusAnotherCopyAction(BuildContext context, AggregatedItem item) => !plusCanReplace(item)
    ? null
    : ItemContextAction(
        icon: plusAnotherCopyIcon,
        label: plusAnotherCopyLabel,
        onSelect: () => plusGetAnotherCopy(context, item),
      );

bool _busy = false;

Future<void> plusGetAnotherCopy(BuildContext context, AggregatedItem item) async {
  if (_busy || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final yes = await plusChoose<bool>(
    context,
    title: '$plusAnotherCopyLabel?',
    text: '${item.name}\nThe one you have stays until the new one is ready.',
    choices: const [(true, plusAnotherCopyIcon, 'Find and download'), (false, Icons.close, 'Cancel')],
  );
  if (yes != true) return;
  void say(String text, int seconds) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: Duration(seconds: seconds)));
  _busy = true;
  say('Looking for another copy. This can take a minute…', 180);
  try {
    final res = await http
        .post(
          Uri.http('${plusServerHost()}:8112', '/replace'),
          headers: {
            'Content-Type': 'application/json',
            'X-Emby-Token': GetIt.instance<MediaServerClient>().accessToken ?? '',
          },
          body: jsonEncode({'itemId': item.id}),
        )
        .timeout(const Duration(minutes: 5));
    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    say('${body['message'] ?? body['error'] ?? 'Could not look for another copy'}', 8);
  } catch (e) {
    plusLog('another copy', e);
    say('Could not look for another copy', 5);
  } finally {
    _busy = false;
  }
}
