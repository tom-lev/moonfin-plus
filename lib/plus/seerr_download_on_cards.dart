// Moonfin+: download progress on Seerr poster cards in Home rows.
//
// Seerr's discover results carry the Radarr/Sonarr queue status (downloadStatus) in their mediaInfo. The official
// app shows it only on the Requests screen and on a title's details; this puts the same bar under the poster.
// Kept in its own file so the merge with the official code touches only one line in each caller.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/models/home_row.dart';
import '../data/repositories/seerr_repository.dart';
import '../data/services/plugin_sync_service.dart';
import '../data/services/seerr/arr_queue.dart';
import '../data/services/seerr/seerr_api_models.dart';
import '../data/services/seerr/seerr_download_progress.dart';
import '../ui/navigation/app_router.dart' show PlayerRouteObserver;
import 'error_log.dart';
import 'outside_title_extras.dart' show plusSeerr;

const _fractionKey = 'PlusDownloadFraction';
const _stateKey = 'PlusDownloadState';

/// The rawData fields for a Seerr card whose title is downloading, empty otherwise. Plain values, since rows can be
/// cached as JSON.
Map<String, Object> plusSeerrDownloadFields(SeerrMediaInfo? info) {
  final summary = SeerrDownloadSummary.forMedia(status: info?.status, items: info?.downloadStatus);
  if (summary == null) return const {};
  return {_fractionKey: summary.fraction, _stateKey: summary.state.index};
}

String _key(String? mediaType, Object? tmdbId) => '$mediaType:$tmdbId';

/// The download to draw for [item], or null. Live progress from [PlusSeerrDownloads] once it has read it, else what
/// the row loaded with.
SeerrDownloadSummary? plusSeerrDownloadOf(AggregatedItem item) {
  final live = PlusSeerrDownloads.instance.live.value;
  if (live != null) return live[_key(item.rawData['SeerrMediaType'] as String?, item.id)];
  final fraction = item.rawData[_fractionKey];
  final state = item.rawData[_stateKey];
  if (fraction is! num || state is! int || state < 0 || state >= SeerrDownloadState.values.length) return null;
  return SeerrDownloadSummary(fraction: fraction.toDouble(), state: SeerrDownloadState.values[state]);
}

/// [item]'s download as a 0-100 percentage for the poster's progress bar, or null. At least 1, so a download that
/// just started still shows.
double? plusSeerrDownloadPercent(AggregatedItem item) {
  if (item.serverId != 'seerr') return null;
  final summary = plusSeerrDownloadOf(item);
  if (summary == null) return null;
  return (summary.fraction * 100).clamp(1, 100).toDouble();
}

/// Whether any of [rows] shows a title whose download is in [keys].
bool plusRowsShowDownloads(List<HomeRow> rows, Set<String> keys) => keys.isNotEmpty &&
    rows.any((row) => row.items.any((item) =>
        item.serverId == 'seerr' && keys.contains(_key(item.rawData['SeerrMediaType'] as String?, item.id))));

typedef _Title = ({String key, bool isMovie, int? tmdbId, int? tvdbId, int? status, List<SeerrDownloadingItem>? items});

/// Live download progress for Home's Seerr cards.
///
/// While Home is on screen and nothing plays: every 30 s it reads from Seerr which titles are downloading (one
/// request), and every 5 s it reads those titles' progress straight from Radarr/Sonarr through Moonbase (one small
/// request per downloading title, none when nothing downloads). Seerr's own figure, which it refreshes only about
/// once a minute, is the fallback when Moonbase can't read the arr.
class PlusSeerrDownloads {
  PlusSeerrDownloads._();
  static final instance = PlusSeerrDownloads._();

  static const _interval = Duration(seconds: 5);
  static const _titlesEvery = 6; // ticks: the title list every 30 s

  /// Title key ('movie:603') to its download; null until the first read.
  final live = ValueNotifier<Map<String, SeerrDownloadSummary>?>(null);

  int _users = 0;
  int _tick = 0;
  bool _busy = false;
  Timer? _timer;
  List<_Title> _titles = const [];
  bool? _allRequests;

  void attach() {
    if (_users++ > 0) return;
    _tick = 0;
    _timer = Timer.periodic(_interval, (_) => unawaited(_poll()));
    unawaited(_poll());
  }

  /// Re-read the list of downloading titles on the next poll (after a new request).
  void refreshSoon() => _tick = 0;

  void detach() {
    if (_users == 0 || --_users > 0) return;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _poll() async {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (_busy ||
        PlayerRouteObserver.instance.isPlayerActive.value ||
        lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden ||
        !GetIt.instance.isRegistered<SeerrRepository>()) {
      return;
    }
    _busy = true;
    try {
      final repo = await plusSeerr();
      if (repo == null) return;
      if (_tick++ % _titlesEvery == 0) await _readTitles(repo);
      final arr = GetIt.instance.isRegistered<PluginSyncService>() &&
          GetIt.instance<PluginSyncService>().arrQueueAvailable;
      final next = <String, SeerrDownloadSummary>{};
      for (final t in _titles) {
        ArrQueue? queue;
        if (arr) {
          try {
            queue = t.isMovie
                ? (t.tmdbId == null ? null : await repo.getArrQueue(tmdbId: t.tmdbId))
                : (t.tvdbId == null ? null : await repo.getArrQueue(tvdbId: t.tvdbId));
          } catch (_) {}
        }
        final summary = SeerrDownloadSummary.forMedia(status: t.status, items: t.items, arrQueue: queue);
        if (summary != null) next[t.key] = summary;
      }
      if (!_same(live.value, next)) live.value = next;
    } catch (e) {
      plusLog('download poll', e);
    } finally {
      _busy = false;
    }
  }

  Future<void> _readTitles(SeerrRepository repo) async {
    final account = GetIt.instance.isRegistered<MediaServerClient>() ? GetIt.instance<MediaServerClient>().userId : null;
    if (_allRequests == null || account != _account) {
      _account = account; // another user may see other requests
      final user = await repo.getCurrentUser();
      _allRequests = user.canViewAllRequests;
      _userId = user.id;
    }
    final response = await repo.getRequests(
      filter: 'processing',
      requestedBy: _allRequests! ? null : _userId,
      limit: 50,
    );
    final seen = <String>{};
    _titles = [
      for (final r in response.results)
        if (r.media case final m? when m.tmdbId != null && seen.add(_key(r.type, m.tmdbId)))
          (
            key: _key(r.type, m.tmdbId),
            isMovie: r.type == 'movie',
            tmdbId: m.tmdbId,
            tvdbId: m.tvdbId,
            status: m.status,
            items: m.downloadStatus,
          ),
    ];
  }

  int? _userId;
  String? _account;

  static bool _same(Map<String, SeerrDownloadSummary>? a, Map<String, SeerrDownloadSummary> b) {
    if (a == null || a.length != b.length) return false;
    for (final e in b.entries) {
      final o = a[e.key];
      if (o == null || o.percent != e.value.percent || o.state != e.value.state) return false;
    }
    return true;
  }
}
