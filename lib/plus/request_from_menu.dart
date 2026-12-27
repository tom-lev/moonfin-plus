// Moonfin+: "Download" in a card's long-press menu, for a title that isn't on the server (Seerr rows, IMDb/TMDB
// lists). It sends the Seerr request right there: the movie, or every season of a series. Seerr hands it to
// Radarr/Sonarr, and the card's download bar (seerr_download_on_cards.dart) follows it from the next poll.

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import '../data/models/aggregated_item.dart';
import '../data/repositories/seerr_repository.dart';
import '../data/services/seerr/seerr_error.dart';
import '../util/tmdb_thumb.dart';
import '../ui/widgets/focus/context_action.dart';
import 'error_log.dart';
import 'outside_title_extras.dart';
import 'seerr_download_on_cards.dart';

/// The Download action for [item], or null when it's a library item or Seerr already has it (requested,
/// downloading, partly or fully available).
ItemContextAction? plusDownloadAction(BuildContext context, AggregatedItem item) {
  final title = outsideTitleOf(item);
  if (title == null || !GetIt.instance.isRegistered<SeerrRepository>()) return null;
  final status = item.seerrStatus;
  if (status != null && status >= 2 && status <= 5) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  return ItemContextAction(
    icon: Icons.download_rounded,
    label: 'Download',
    onSelect: () async {
      final name = item.name;
      void say(String text) => messenger?.showSnackBar(SnackBar(content: Text(text)));
      try {
        final repo = await plusSeerr();
        if (repo == null) return say('Seerr is not available right now');
        // An IMDb list card may have only its IMDb id: plusSeerrDetails finds the TMDB title for it.
        var tmdbId = int.tryParse(title.tmdbId ?? '');
        tmdbId ??= (await plusSeerrDetails(title))?['tmdbId'] as int?;
        if (tmdbId == null) return say('Could not find "$name" in Seerr');
        await repo.createRequest(mediaId: tmdbId, mediaType: title.type, allSeasons: title.type == 'tv');
        PlusSeerrDownloads.instance.refreshSoon();
        say('Downloading "$name"');
      } on SeerrRequestException catch (e) {
        say(e.kind == SeerrRequestErrorKind.duplicate
            ? '"$name" was already requested'
            : 'Could not request "$name"');
      } catch (e) {
        plusLog('request', e);
        say('Could not request "$name"');
      }
    },
  );
}
