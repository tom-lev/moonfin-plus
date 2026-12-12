// Moonfin+: download progress on Seerr poster cards in Home rows.
//
// Seerr's discover results carry the Radarr/Sonarr queue status (downloadStatus) in their mediaInfo. The official
// app shows it only on the Requests screen and on a title's details; this puts the same bar under the poster.
// Kept in its own file so the merge with the official code touches only one line in each caller.

import '../data/models/aggregated_item.dart';
import '../data/services/seerr/seerr_api_models.dart';
import '../data/services/seerr/seerr_download_progress.dart';

const _fractionKey = 'PlusDownloadFraction';
const _stateKey = 'PlusDownloadState';

/// The rawData fields for a Seerr card whose title is downloading, empty otherwise. Plain values, since rows can be
/// cached as JSON.
Map<String, Object> plusSeerrDownloadFields(SeerrMediaInfo? info) {
  final summary = SeerrDownloadSummary.forMedia(status: info?.status, items: info?.downloadStatus);
  if (summary == null) return const {};
  return {_fractionKey: summary.fraction, _stateKey: summary.state.index};
}

/// The download to draw under [item]'s poster, or null.
SeerrDownloadSummary? plusSeerrDownloadOf(AggregatedItem item) {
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
