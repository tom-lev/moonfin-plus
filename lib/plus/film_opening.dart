// Moonfin+: what shows while a film or an episode opens, in place of black with a turning logo: its wide picture over the
// whole screen, its logo, and what it is. Three short lines fill as the start really goes on: found on the server, the
// file is open, the picture is on its way. Nothing moves in between, since the TV needs all it has for the first picture
// (film_start.dart takes this down when that is there).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:playback_core/playback_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/services/media_server_client_factory.dart';
import '../ui/widgets/bounded_network_image.dart';
import 'title_logo.dart';

/// The wide picture of a film, or of an episode's show. The same address the title's page uses, so it's usually on the TV already;
/// the home server makes it ahead (media-server scripts/warm_library.py).
String? plusBackdropUrlFor(AggregatedItem item) {
  if (!GetIt.instance.isRegistered<MediaServerClientFactory>()) return null;
  final own = item.type != 'Episode' && item.backdropImageTags.isNotEmpty;
  final id = own ? item.id : item.parentBackdropItemId;
  final tag = own ? item.backdropImageTags.first : item.parentBackdropImageTags.firstOrNull;
  if (id == null || tag == null) return null;
  final factory = GetIt.instance<MediaServerClientFactory>();
  final api = factory.getClientIfExists(item.serverId)?.imageApi ?? factory.getActiveClient().imageApi;
  return api.getBackdropImageUrl(id, maxWidth: 1920, tag: tag);
}

/// "Season 2, Episode 1  ·  22m" or "2000  ·  1h 42m".
String plusOpeningLine(AggregatedItem item) {
  final long = item.runtime?.inMinutes ?? 0;
  final season = item.parentIndexNumber, episode = item.indexNumber;
  return [
    if (item.type == 'Episode') ...[
      if (episode != null) season == null ? 'Episode $episode' : season == 0 ? 'Special $episode' : 'Season $season, Episode $episode',
    ] else if (item.productionYear case final year?)
      '$year',
    if (long >= 60) '${long ~/ 60}h ${long % 60}m' else if (long > 0) '${long}m',
  ].join('  ·  ');
}

/// How many of the three lines are full.
int plusOpeningStep(PlaybackBringupPhase phase, {required bool dataCame}) => switch (phase) {
  PlaybackBringupPhase.opening || PlaybackBringupPhase.waitingForReady || PlaybackBringupPhase.seekingResume => dataCame ? 3 : 2,
  PlaybackBringupPhase.resolving => 1,
  _ => 0,
};

class PlusFilmOpening extends StatefulWidget {
  const PlusFilmOpening({super.key, required this.item, required this.phase, required this.buffered, this.backdrop = plusBackdropUrlFor});

  /// Null until it's known what is being opened.
  final AggregatedItem? item;
  final PlaybackBringupPhase phase;

  /// How far the player has read, in the film.
  final Stream<Duration> buffered;
  final String? Function(AggregatedItem item) backdrop;

  @override
  State<PlusFilmOpening> createState() => _PlusFilmOpeningState();
}

class _PlusFilmOpeningState extends State<PlusFilmOpening> {
  StreamSubscription<Duration>? _listening;
  bool _came = false;

  @override
  void initState() {
    super.initState();
    _listening = widget.buffered.listen((read) {
      // What was read of the film before doesn't count.
      final came = read > Duration.zero && plusOpeningStep(widget.phase, dataCame: false) == 2;
      if (came && !_came) setState(() => _came = true);
    });
  }

  @override
  void dispose() {
    unawaited(_listening?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = MediaQuery.sizeOf(context).height / 1080, item = widget.item;
    final picture = item == null ? null : widget.backdrop(item);
    final full = plusOpeningStep(widget.phase, dataCame: _came);
    TextStyle style(double size, FontWeight weight, Color color) => TextStyle(
      fontSize: size * u,
      fontWeight: weight,
      color: color,
      height: 1.2,
      shadows: [Shadow(blurRadius: 6 * u, offset: Offset(0, 2 * u))],
    );
    final episode = item?.type == 'Episode';
    final name = item == null ? '' : (episode ? item.seriesName ?? '' : item.name);
    return MediaQuery.withNoTextScaling(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xFF07080C),
          child: Stack(fit: StackFit.expand, children: [
            if (picture != null)
              BoundedNetworkImage(key: ValueKey(picture), imageUrl: picture, maxWidth: 1920, errorBuilder: (_, _, _) => const SizedBox.shrink()),
            if (picture != null) ...const [
              DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xCC000000), Color(0x66000000), Color(0x00000000)], stops: [0, .38, .66])),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x00000000), Color(0xDD000000)],
                    stops: [0, .55, 1],
                  ),
                ),
              ),
            ],
            Positioned(
              left: 96 * u,
              bottom: 70 * u,
              width: 900 * u,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (item != null) ...[
                  PlusTitleLogo(
                    item: item,
                    height: 230 * u,
                    maxWidth: 640 * u,
                    fallback: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: style(64, FontWeight.w700, Colors.white)),
                  ),
                  SizedBox(height: 30 * u),
                  if (episode) ...[
                    Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style(44, FontWeight.w700, Colors.white)),
                    SizedBox(height: 8 * u),
                  ],
                  Text(plusOpeningLine(item), maxLines: 1, style: style(29, FontWeight.w400, const Color(0xFFD5D9E2))),
                  SizedBox(height: 38 * u),
                ],
                Row(children: [
                  for (var i = 0; i < 3; i++)
                    Container(
                      width: 86 * u,
                      height: 5 * u,
                      margin: EdgeInsets.only(right: 10 * u),
                      decoration: BoxDecoration(color: i < full ? Colors.white : Colors.white24, borderRadius: BorderRadius.circular(3 * u)),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
