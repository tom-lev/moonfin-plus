// Moonfin+: details and IMDb ratings for "outside" cards (Seerr rows, IMDb/TMDB lists: titles not on the server).
//
// The official app reads their overview through the Moonfin plugin's TMDB proxy, which needs a TMDB key on the
// server; without one the panel shows no description. Seerr already talks to TMDB, so the details come from Seerr.
// IMDb ratings come from the home server's imdb-ratings service (port 8106 on the Jellyfin host), which serves IMDb's
// own daily ratings file; the IMDb id comes from the card or from Seerr's details.

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';

import '../data/models/aggregated_item.dart';
import '../data/repositories/seerr_repository.dart';
import '../data/services/media_server_client_factory.dart';
import '../util/tmdb_thumb.dart';
import 'error_log.dart';

const _ratingsPort = 8106;

final _details = <String, Future<Map<String, dynamic>?>>{};
final _ratings = <String, Future<double?>>{};
final _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 4), receiveTimeout: const Duration(seconds: 4)));

/// Seerr, signed in and ready, or null when it isn't set up or doesn't answer. It connects lazily: right after the app
/// starts [SeerrRepository.isAvailable] is false until someone asks it to connect.
Future<SeerrRepository?> plusSeerr() async {
  if (!GetIt.instance.isRegistered<SeerrRepository>()) return null;
  final repo = await GetIt.instance.getAsync<SeerrRepository>();
  await repo.ensureInitialized();
  return repo.isAvailable ? repo : null;
}

/// TMDB-shaped details ('overview', 'genres', 'runTimeTicks', plus 'imdbId') for an outside [title], read through
/// Seerr. Null when Seerr isn't set up or the title has no TMDB id. Cached per title.
Future<Map<String, dynamic>?> plusSeerrDetails(({String type, String? tmdbId, String? imdbId}) title) async {
  var tmdbId = int.tryParse(title.tmdbId ?? '');
  // An IMDb list card may carry only its IMDb id: Seerr's search finds the TMDB title for one.
  if (tmdbId == null && (title.imdbId ?? '').startsWith('tt')) tmdbId = await _tmdbIdFor(title.imdbId!, title.type);
  if (tmdbId == null) return null;
  return _details['${title.type}:$tmdbId'] ??= _readDetails(title.type, tmdbId);
}

final _tmdbIds = <String, Future<int?>>{};

Future<int?> _tmdbIdFor(String imdbId, String type) => _tmdbIds[imdbId] ??= () async {
      try {
        final repo = await plusSeerr();
        if (repo == null) throw StateError('Seerr is not ready'); // not cached: a later focus tries again
        // Seerr looks an id up only with its prefix ('imdb:tt…'); a bare 'tt…' runs a text search that finds nothing.
        final page = await repo.search('imdb:$imdbId');
        final hits = page.results.where((r) => r.mediaType == type);
        return (hits.isNotEmpty ? hits.first : (page.results.isNotEmpty ? page.results.first : null))?.id;
      } catch (_) {
        _tmdbIds.remove(imdbId);
        return null;
      }
    }();

Future<Map<String, dynamic>?> _readDetails(String type, int tmdbId) async {
  try {
    final repo = await plusSeerr();
    if (repo == null) throw StateError('Seerr is not ready');
    if (type == 'movie') {
      final d = await repo.getMovieDetails(tmdbId);
      return {
        'tmdbId': tmdbId,
        'overview': d.overview,
        'genres': [for (final g in d.genres) g.name],
        if ((d.runtime ?? 0) > 0) 'runTimeTicks': d.runtime! * 60 * 10000000,
        'imdbId': d.externalIds?.imdbId,
      };
    }
    final d = await repo.getTvDetails(tmdbId);
    return {
      'tmdbId': tmdbId,
      'overview': d.overview,
      'genres': [for (final g in d.genres) g.name],
      if ((d.numberOfSeasons ?? 0) > 0) 'seasonCount': d.numberOfSeasons,
      'imdbId': d.externalIds?.imdbId,
    };
  } catch (e) {
    plusLog('outside details', e);
    _details.remove('$type:$tmdbId'); // let a later focus try again
    return null;
  }
}

/// IMDb's rating for [imdbId] from the home server, or null. Cached.
Future<double?> plusImdbRating(String imdbId) => _ratings[imdbId] ??= _readRating(imdbId);

Future<double?> _readRating(String imdbId) async {
  try {
    final base = GetIt.instance<MediaServerClientFactory>().getActiveClient().baseUrl;
    final host = Uri.parse(base).host;
    final r = await _dio.get<Map<String, dynamic>>('http://$host:$_ratingsPort/ratings',
        queryParameters: {'ids': imdbId});
    return (r.data?[imdbId] as num?)?.toDouble();
  } catch (e) {
    plusLog('imdb rating', e);
    _ratings.remove(imdbId);
    return null;
  }
}

/// {'imdb': rating} for an outside card, or null (library items, no IMDb id, or no rating).
Future<Map<String, double>?> plusOutsideImdbRatings(AggregatedItem item) async {
  final title = outsideTitleOf(item);
  if (title == null) return null;
  final imdbId = title.imdbId ?? (await plusSeerrDetails(title))?['imdbId'] as String?;
  if (imdbId == null || !imdbId.startsWith('tt')) return null;
  final rating = await plusImdbRating(imdbId);
  return rating == null ? null : {'imdb': rating};
}
