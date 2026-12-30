import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/plus/short_subtitles.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/widgets/playback/track_picker.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:playback_core/playback_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> track(int index, String? language) => {
  'Type': 'Subtitle', 'Index': index, 'Codec': 'subrip', 'IsExternal': true, 'Language': language, 'DisplayTitle': '${language ?? 'nameless'} $index',
};

class _Manager extends PlaybackManager {
  _Manager(this.streams, this.current);

  final List<Map<String, dynamic>> streams;
  final int? current;
  final picked = <int>[];

  @override
  int? get subtitleStreamIndex => current;

  @override
  Future<int?> getSubtitleStreamIndexAsync() async => current;

  @override
  StreamResolutionResult? get currentResolution =>
      StreamResolutionResult(streamUrl: 'http://x/y', mediaSourceId: 's', playMethod: StreamPlayMethod.directPlay, mediaStreams: streams);

  @override
  Future<void> changeSubtitleTrack(int streamIndex, {bool userInitiated = true, bool refreshStreams = false}) async => picked.add(streamIndex);
}

void main() {
  const others = ['ara', 'dan', 'ger', 'gre', 'fin', 'fre'];
  final many = [track(2, 'eng'), for (final (i, l) in others.indexed) track(3 + i, l), track(9, 'heb'), track(10, null)];

  test('what stays in the short list', () {
    List<Object?> short(List<Map<String, dynamic>> l, [int? on]) => [for (final s in plusShortSubtitles(l, current: on)) s['Index']];
    expect(short(many), [2, 9]);
    expect(short(many, 5), [2, 5, 9]); // the one that is on
    expect(short([track(1, 'heb'), track(2, 'fre'), track(3, 'ger')]), [1, 2, 3]); // two rows aren't worth hiding
    expect(short([for (final (i, l) in others.indexed) track(i, l)]), hasLength(6)); // nothing of ours in it
    expect(short([track(1, 'en-US'), for (final (i, l) in others.indexed) track(3 + i, l)]), [1]);
  });

  setUp(() async {
    PlatformDetection.setTvMode(true);
    await GetIt.instance.reset();
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    GetIt.instance.registerSingleton<UserPreferences>(UserPreferences(store));
  });
  tearDown(() async {
    PlatformDetection.setTvMode(false);
    await GetIt.instance.reset();
  });

  Future<_Manager> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final manager = _Manager(many, 2);
    addTearDown(manager.dispose);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => TrackPicker.show(context, manager: manager, audio: false, clientFor: (_) => throw UnimplementedError()),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return manager;
  }

  testWidgets('the short list picks the right track', (tester) async {
    final manager = await open(tester);
    expect(find.textContaining('ger'), findsNothing);
    expect(find.text('More languages (7)'), findsOneWidget);
    await tester.tap(find.textContaining('heb 9'));
    await tester.pumpAndSettle();
    expect(manager.picked, [9]);
  });

  testWidgets('the row for the rest opens the whole list', (tester) async {
    final manager = await open(tester);
    await tester.tap(find.text('More languages (7)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('More languages'), findsNothing);
    await tester.tap(find.textContaining('ger 5'));
    await tester.pumpAndSettle();
    expect(manager.picked, [5]);
  });
}
