import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/plus/film_start.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:playback_core/playback_core.dart';

void main() {
  setUp(() => PlatformDetection.setTvMode(true));
  tearDown(() => PlatformDetection.setTvMode(false));
  PlaybackBringupState at(PlaybackBringupPhase p) => PlaybackBringupState(phase: p);

  test('the screen goes with the first picture of this film, not of the one before', () {
    final frames = ValueNotifier(4);
    var told = 0;
    final s = PlusFilmStart(frames, () => told++);
    s.follow(at(PlaybackBringupPhase.resolving));
    frames.value++; // a trailer on the home screen, still ending
    expect((s.shown, s.opening), (false, false));
    s.follow(at(PlaybackBringupPhase.opening));
    expect((s.shown, s.opening), (false, true));
    frames.value++;
    expect((s.shown, told), (true, 1));
    s.follow(at(PlaybackBringupPhase.ready));
    expect((s.shown, s.opening), (true, false));
    // The next episode starts over.
    s.follow(at(PlaybackBringupPhase.resolving));
    expect(s.shown, isFalse);
    s.follow(at(PlaybackBringupPhase.opening));
    expect(s.shown, isFalse);
    s.dispose();
    frames.value++;
    expect(told, 1);
  });

  test('its own picture shows only for something new', () {
    final frames = ValueNotifier(0), s = PlusFilmStart(frames, () {});
    PlaybackBringupState of(PlaybackBringupPhase p, [String? id]) => PlaybackBringupState(phase: p, itemId: id);
    expect(s.waiting, isFalse);
    s.follow(of(PlaybackBringupPhase.preparing));
    expect(s.waiting, isTrue);
    s.follow(of(PlaybackBringupPhase.opening, 'a'));
    expect(s.waiting, isTrue);
    frames.value++;
    expect(s.waiting, isFalse);
    s.follow(of(PlaybackBringupPhase.ready, 'a'));
    // Another sound track opens the same film again.
    s.follow(of(PlaybackBringupPhase.resolving, 'a'));
    expect(s.waiting, isFalse);
    s.follow(of(PlaybackBringupPhase.ready, 'a'));
    // The next episode.
    s.follow(of(PlaybackBringupPhase.resolving, 'b'));
    expect(s.waiting, isTrue);
    s.follow(of(PlaybackBringupPhase.failed, 'b'));
    expect(s.waiting, isFalse);
  });

  testWidgets('standing still means no more frames are asked for', (tester) async {
    Widget page(bool still) => MaterialApp(home: PlusStill(still: still, child: const CircularProgressIndicator()));
    await tester.pumpWidget(page(false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(page(true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
