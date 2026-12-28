// Moonfin+: seasons a show has that aren't on the server stand in the season picker with the others, in order and
// dimmed. OK on one asks whether to get it (through Seerr); one that is already on its way only says so. Seerr's list
// is the one the page already loads for its own tab, so nothing more is asked of any server.

import 'dart:async';

import 'package:flutter/material.dart';

import '../data/services/seerr/seerr_api_models.dart';
import '../data/services/seerr/seerr_error.dart';
import '../data/viewmodels/seerr_media_detail_view_model.dart';
import 'error_log.dart';
import 'outside_title_extras.dart' show plusSeerr;
import 'plus_choice_dialog.dart';

/// False shows only the seasons on the server.
const plusMissingSeasonsEnabled = true;

/// Season number -> whether it's on its way. Empty until Seerr answered, and for a show it doesn't know. [have] = the
/// seasons on the server; specials and seasons that haven't started airing are left out.
Map<int, bool> plusMissingSeasons({
  required Iterable<SeerrSeason> seasons,
  required Set<int> have,
  required Map<int, int> status,
  required DateTime now,
}) {
  final today = now.toIso8601String().substring(0, 10);
  return {
    for (final s in seasons)
      if (s.seasonNumber > 0 &&
          !have.contains(s.seasonNumber) &&
          (s.episodeCount ?? 0) > 0 &&
          (s.airDate ?? '').isNotEmpty &&
          s.airDate!.compareTo(today) <= 0)
        s.seasonNumber: status[s.seasonNumber] == SeerrMediaStatus.pending ||
            status[s.seasonNumber] == SeerrMediaStatus.processing,
  };
}

Map<int, bool> plusMissingSeasonsOf(SeerrMediaDetailViewModel? seerr, Iterable<int> have) {
  final tv = seerr?.state.tv;
  if (!plusMissingSeasonsEnabled || tv == null || have.isEmpty) return const {};
  final status = SeerrQualityStatus.of(
    is4k: false,
    mediaInfo: seerr!.state.mediaInfo,
    canManageRequests: false,
    currentUserId: null,
  ).seasonStatus;
  return plusMissingSeasons(seasons: tv.seasons, have: have.toSet(), status: status, now: DateTime.now());
}

/// A chip's label, with a small icon before it when it has one.
class PlusChipIcon extends StatelessWidget {
  const PlusChipIcon({super.key, required this.icon, required this.color, required this.child});

  final IconData? icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => icon == null
      ? child
      : Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [Icon(icon, size: 16, color: color), child]);
}

bool _busy = false;

Future<void> plusAskForSeason(
  BuildContext context,
  SeerrMediaDetailViewModel seerr,
  int season, {
  required bool onItsWay,
}) async {
  if (_busy) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));
  if (onItsWay) return say('Season $season is on its way. Telegram will say when');
  _busy = true;
  try {
    final yes = await plusChoose<bool>(
      context,
      title: 'Get season $season?',
      text: 'Season $season of ${seerr.state.displayTitle} is not on the server.',
      choices: [(true, Icons.download_rounded, 'Get season $season'), (false, Icons.close, 'Not now')],
    );
    if (yes != true) return;
    final repo = await plusSeerr();
    if (repo == null) return say('Seerr is not available right now');
    await repo.createRequest(mediaId: seerr.state.tmdbId, mediaType: 'tv', seasons: [season]);
    say('Season $season is on its way. Telegram will say when');
    unawaited(seerr.load('${seerr.state.tmdbId}', 'tv')); // so the season shows as on its way
  } on SeerrRequestException catch (e) {
    say(e.kind == SeerrRequestErrorKind.duplicate ? 'Season $season was already requested' : 'Could not request season $season');
  } catch (e) {
    plusLog('missing season', e);
    say('Could not request season $season');
  } finally {
    _busy = false;
  }
}
