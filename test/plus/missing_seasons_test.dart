import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/plus/missing_seasons.dart';

SeerrSeason _season(int n, {int episodes = 10, String? aired = '2020-01-01'}) =>
    SeerrSeason(seasonNumber: n, episodeCount: episodes, airDate: aired);

void main() {
  test('only aired seasons the server lacks, with the ones on their way marked', () {
    final missing = plusMissingSeasons(
      seasons: [
        _season(0),
        _season(1),
        _season(2),
        _season(3),
        _season(4),
        _season(5, aired: '2027-01-01'),
        _season(6, aired: null),
        _season(7, episodes: 0),
      ],
      have: {1, 3},
      status: {1: SeerrMediaStatus.available, 4: SeerrMediaStatus.processing},
      now: DateTime(2026, 12, 28),
    );
    expect(missing, {2: false, 4: true});
  });
}
