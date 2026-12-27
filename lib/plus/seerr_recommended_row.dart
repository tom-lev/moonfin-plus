// Moonfin+: a Home row of titles recommended from what you watched, that aren't on the server yet. Each card is a
// Seerr card, so opening it offers the request (download) like any Seerr row.
//
// Seeds: the last movies and series played on the server (episodes count for their series). For each, Seerr's
// TMDB recommendations. Titles recommended by two or more of them come first; the rest take turns, one from each seed
// (newest seed first), so one show you just watched doesn't fill the row. Titles already available, partly available,
// requested or downloading are left out.

import 'dart:async';

import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/models/home_row.dart';
import '../data/services/seerr/seerr_api_models.dart';
import 'error_log.dart';
import 'outside_title_extras.dart' show plusSeerr;

class PlusRecommendedRow {
  PlusRecommendedRow._();

  static const rowId = 'plus_seerr_recommended';
  static const _seeds = 8;
  static const _maxItems = 30;
  static const _refreshAfter = Duration(hours: 6);
  static const _retryAfter = Duration(minutes: 1); // Seerr or the server didn't answer

  static HomeRow? _row;
  static DateTime? _nextLoad;
  static String? _user; // whose history the row was made from
  static Future<void>? _loading;

  /// The row once loaded (null before, or when Seerr or the history gives nothing). Starts a load in the background
  /// when there is none or it's older than [_refreshAfter]; [onLoaded] runs when a new row is ready.
  static HomeRow? current(MediaServerClient client, void Function() onLoaded) {
    final user = '${client.baseUrl}|${client.userId}';
    if (user != _user) {
      _user = user;
      _row = null;
      _nextLoad = null;
      _loading = null;
    }
    final stale = _nextLoad == null || DateTime.now().isAfter(_nextLoad!);
    if (stale && _loading == null) {
      late final Future<void> loading;
      loading = _load(client).then((row) {
        if (user != _user) return; // another user signed in meanwhile
        _row = row;
        _nextLoad = DateTime.now().add(_refreshAfter);
        try {
          onLoaded();
        } catch (_) {} // the Home that asked may be gone by now
      }).catchError((Object e) {
        plusLog('recommended row', e);
        // The last row stays; try again soon, not on every rebuild.
        if (user == _user) _nextLoad = DateTime.now().add(_retryAfter);
      }).whenComplete(() {
        if (identical(_loading, loading)) _loading = null;
      });
      _loading = loading;
    }
    return _row;
  }

  /// The row goes after Continue Watching / Next Up when there is one, else third.
  static List<HomeRow> insertInto(List<HomeRow> rows, HomeRow row) {
    var at = rows.indexWhere((r) {
      final id = r.id.toLowerCase();
      return id.contains('resume') || id.contains('nextup') || id.contains('continue');
    });
    at = at < 0 ? (rows.length < 2 ? rows.length : 2) : at + 1;
    return [...rows.take(at), row, ...rows.skip(at)];
  }

  static Future<HomeRow?> _load(MediaServerClient client) async {
    final repo = await plusSeerr();
    if (repo == null) throw StateError('Seerr is not ready');

    final seeds = await _recentSeeds(client);
    if (seeds.isEmpty) return null;

    final scored = <String, ({SeerrDiscoverItem item, String type, double score})>{};
    final perSeed = [for (final _ in seeds) <String>[]]; // each seed's own keys, in its order
    final hits = <String, int>{}; // how many seeds recommend a key
    final pages = await Future.wait([
      for (final s in seeds)
        (s.isMovie ? repo.getMovieRecommendations(s.tmdbId) : repo.getTvRecommendations(s.tmdbId))
            .then<List<SeerrDiscoverItem>>((p) => p.results)
            .catchError((Object _) => const <SeerrDiscoverItem>[]),
    ]);
    final seen = {for (final s in seeds) '${s.isMovie ? 'movie' : 'tv'}:${s.tmdbId}'};
    for (var i = 0; i < pages.length; i++) {
      final weight = (seeds.length - i).toDouble(); // the most recent seed counts most
      final type = seeds[i].isMovie ? 'movie' : 'tv';
      for (final item in pages[i]) {
        if (item.isNsfw) continue;
        final status = item.mediaInfo?.status ?? 1;
        if (status >= 2 && status <= 5) continue; // pending, processing, partly available, available
        final itemType = item.mediaType ?? type;
        final key = '$itemType:${item.id}';
        if (seen.contains(key)) continue;
        final prev = scored[key];
        scored[key] = (item: prev?.item ?? item, type: itemType, score: (prev?.score ?? 0) + weight);
        if (!perSeed[i].contains(key)) {
          perSeed[i].add(key);
          hits[key] = (hits[key] ?? 0) + 1;
        }
      }
    }
    if (scored.isEmpty) return null;
    // Shared picks first (by score), then one at a time from each seed in turn.
    final order = <String>[
      ...(scored.keys.where((k) => (hits[k] ?? 0) >= 2).toList()
        ..sort((a, b) => scored[b]!.score.compareTo(scored[a]!.score))),
    ];
    final taken = order.toSet();
    for (var round = 0; order.length < _maxItems; round++) {
      var added = false;
      for (final keys in perSeed) {
        if (round < keys.length && taken.add(keys[round])) {
          order.add(keys[round]);
          added = true;
        }
      }
      if (!added && perSeed.every((k) => round >= k.length)) break;
    }
    final ranked = [for (final k in order) scored[k]!];

    return HomeRow(
      id: rowId,
      title: 'Recommended For You',
      subtitle: 'From what you watched · not on the server yet',
      rowType: HomeRowType.pluginDynamic,
      items: [for (final r in ranked.take(_maxItems)) _card(r.item, r.type)],
    );
  }

  /// The last played movies and series (an episode stands for its series), newest first, with their TMDB ids.
  static Future<List<({bool isMovie, int tmdbId})>> _recentSeeds(MediaServerClient client) async {
    final played = await client.itemsApi.getItems(
      sortBy: 'DatePlayed',
      sortOrder: 'Descending',
      filters: const ['IsPlayed'],
      recursive: true,
      includeItemTypes: const ['Movie', 'Episode'],
      limit: 60,
      fields: 'ProviderIds,SeriesId',
      enableTotalRecordCount: false,
    );
    final order = <String>[]; // 'm:<itemId>' or 's:<seriesId>'
    final movieTmdb = <String, int>{};
    for (final raw in (played['Items'] as List? ?? const [])) {
      final m = raw as Map<String, dynamic>;
      if (m['Type'] == 'Movie') {
        final tmdb = int.tryParse('${(m['ProviderIds'] as Map?)?['Tmdb'] ?? ''}');
        if (tmdb != null && !order.contains('m:${m['Id']}')) {
          order.add('m:${m['Id']}');
          movieTmdb['m:${m['Id']}'] = tmdb;
        }
      } else if (m['SeriesId'] != null && !order.contains('s:${m['SeriesId']}')) {
        order.add('s:${m['SeriesId']}');
      }
      if (order.length >= _seeds) break;
    }
    final seriesIds = [for (final o in order) if (o.startsWith('s:')) o.substring(2)];
    final seriesTmdb = <String, int>{};
    if (seriesIds.isNotEmpty) {
      final series = await client.itemsApi.getItems(ids: seriesIds, fields: 'ProviderIds', enableTotalRecordCount: false);
      for (final raw in (series['Items'] as List? ?? const [])) {
        final m = raw as Map<String, dynamic>;
        final tmdb = int.tryParse('${(m['ProviderIds'] as Map?)?['Tmdb'] ?? ''}');
        if (tmdb != null) seriesTmdb['s:${m['Id']}'] = tmdb;
      }
    }
    return [
      for (final o in order)
        if (o.startsWith('m:') && movieTmdb[o] != null)
          (isMovie: true, tmdbId: movieTmdb[o]!)
        else if (o.startsWith('s:') && seriesTmdb[o] != null)
          (isMovie: false, tmdbId: seriesTmdb[o]!),
    ];
  }

  /// The same card data the Seerr rows build, so the card opens the Seerr page with its request button.
  static AggregatedItem _card(SeerrDiscoverItem item, String mediaType) {
    final date = item.releaseDate ?? item.firstAirDate;
    return AggregatedItem(
      id: item.id.toString(),
      serverId: 'seerr',
      rawData: {
        'Name': item.displayTitle,
        'Type': mediaType == 'tv' ? 'Series' : 'Movie',
        'Overview': item.overview ?? '',
        'PosterPath': item.posterPath ?? '',
        'BackdropPath': item.backdropPath ?? '',
        'ProductionYear': (date != null && date.length >= 4) ? int.tryParse(date.substring(0, 4)) : null,
        'SeerrMediaType': mediaType,
        'SeerrStatus': item.mediaInfo?.status,
        if ((item.voteAverage ?? 0) > 0) 'CommunityRating': item.voteAverage,
        'Popularity': item.popularity,
      },
    );
  }
}
