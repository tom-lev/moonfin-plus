// Moonfin+: after the last episode the server has, when there is another season: "Get season 3?", one press, and it's
// requested through Seerr. The player reports what it plays; the question comes once the player is closed near the
// episode's end. The home server (plus-api, GET :8114/season/next) knows whether there is a season to ask for.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/services/seerr/seerr_error.dart';
import '../ui/navigation/app_router.dart';
import 'error_log.dart';
import 'outside_title_extras.dart' show plusSeerr;
import 'plus_choice_dialog.dart';
import 'text_sizes.dart' show plusServerHost;

class PlusNextSeason {
  PlusNextSeason._();

  static String? _finished; // the episode playing now, once it's nearly over
  static final _askedFor = <String>{}; // once per season and run

  static void playing(Object? item, Duration position, Duration duration) {
    // Stopping clears the item, the length or the position before the player closes: that says nothing new.
    if (item is! AggregatedItem || duration <= Duration.zero || position < const Duration(seconds: 2)) return;
    if (item.type != 'Episode' || duration < const Duration(minutes: 5)) {
      _finished = null;
      return;
    }
    // Credits: the last tenth, at most four minutes.
    final left = duration - position;
    final credits = duration ~/ 10 < const Duration(minutes: 4) ? duration ~/ 10 : const Duration(minutes: 4);
    _finished = left <= credits ? item.id : null;
  }

  static void playerClosed() {
    final id = _finished;
    _finished = null;
    if (id != null) unawaited(_offer(id));
  }

  static Future<void> _offer(String episodeId) async {
    try {
      final res = await http.get(
        Uri.http('${plusServerHost()}:8114', '/season/next', {'item': episodeId}),
        headers: {'X-Emby-Token': GetIt.instance<MediaServerClient>().accessToken ?? ''},
      ).timeout(const Duration(seconds: 40));
      final next = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final tmdbId = next['tmdbId'], season = next['season'];
      if (res.statusCode != 200 || tmdbId is! int || season is! int) return;
      // Another episode may have started meanwhile.
      final context = appRouter.routerDelegate.navigatorKey.currentContext;
      if (context == null || !context.mounted || PlayerRouteObserver.instance.isPlayerActive.value) return;
      if (!_askedFor.add('$tmdbId:$season')) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      final yes = await plusChoose<bool>(
        context,
        title: 'Get season $season?',
        text: 'That was the last episode of ${next['name']} on the server.',
        choices: [(true, Icons.download_rounded, 'Get season $season'), (false, Icons.close, 'Not now')],
      );
      if (yes != true) return;
      void say(String text) => messenger?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));
      final repo = await plusSeerr();
      if (repo == null) return say('Seerr is not available right now');
      try {
        await repo.createRequest(mediaId: tmdbId, mediaType: 'tv', seasons: [season]);
        say('Season $season is on its way. Telegram will say when');
      } on SeerrRequestException catch (e) {
        say(e.kind == SeerrRequestErrorKind.duplicate ? 'Season $season was already requested' : 'Could not request season $season');
      }
    } catch (e) {
      plusLog('next season', e);
    }
  }
}
