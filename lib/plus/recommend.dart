// Moonfin+: "Recommend" in the long-press menu of a movie or a show: sends its poster and description to one person, on
// WhatsApp (email if that fails). Who that is, and the words, are the home server's (clips, :8115/recommend); the app
// only shows the name and asks before sending. An episode or a season stands for its show.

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

const plusRecommendIcon = Icons.recommend_outlined;

ItemContextAction? plusRecommendAction(BuildContext context, AggregatedItem item) {
  const types = {'Movie', 'Series', 'Season', 'Episode'};
  if (!types.contains(item.type) || item.serverId == 'seerr' || plusServerHost() == null) return null;
  return ItemContextAction(
    icon: plusRecommendIcon,
    label: 'Recommend',
    onSelect: () => plusRecommend(context, item),
  );
}

Future<Map<String, dynamic>> _call([Map<String, Object?>? body]) async {
  final uri = Uri.http('${plusServerHost()}:8115', '/recommend');
  final headers = {
    'Content-Type': 'application/json',
    'X-Emby-Token': GetIt.instance<MediaServerClient>().accessToken ?? '',
  };
  final res = await (body == null
      ? http.get(uri, headers: headers).timeout(const Duration(seconds: 8))
      : http.post(uri, headers: headers, body: jsonEncode(body)).timeout(const Duration(minutes: 2)));
  return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
}

bool _busy = false;

Future<void> plusRecommend(BuildContext context, AggregatedItem item) async {
  if (_busy || !context.mounted) return;
  _busy = true;
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text, {int seconds = 5}) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: Duration(seconds: seconds)));
  try {
    final to = (await _call())['name'];
    if (to is! String || to.isEmpty) return say('Nobody to recommend to was chosen on the server');
    if (!context.mounted) return;
    final ofShow = item.type == 'Season' || item.type == 'Episode';
    final yes = await plusChoose<bool>(
      context,
      title: 'Recommend to $to?',
      text: '${ofShow ? item.seriesName ?? item.name : item.name}: its poster and description are sent.',
      choices: const [(true, Icons.send_outlined, 'Send'), (false, Icons.close, 'Cancel')],
    );
    if (yes != true) return;
    say('Sending…', seconds: 60);
    final res = await _call({'itemId': item.id});
    say('${res['msg'] ?? 'Could not send'}');
    if (res['ok'] != true) plusLog('recommend', StateError('${res['msg']}'));
  } catch (e) {
    plusLog('recommend', e);
    say('Could not send');
  } finally {
    _busy = false;
  }
}
