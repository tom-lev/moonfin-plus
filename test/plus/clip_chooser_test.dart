import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/plus/clip_chooser.dart';

final _dot = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

void main() {
  const window = PlusClipWindow(id: 'x', from: 361, to: 481, start: 451, end: 481, targets: [(id: 'me', name: 'WhatsApp to A'), (id: 'you', name: 'WhatsApp to B')]);
  final all = {
    'strip': [for (var i = 0; i < 12; i++) i],
    'have': [for (var i = 440; i <= 481; i++) i],
    'lines': [
      [450.0, 452.5, 'First line'],
      [470, 472, 'שלום לך'],
    ],
    'done': true,
  };

  test('times', () {
    expect([plusClipTime(376), plusClipTime(59), plusClipTime(3725)], ['6:16', '0:59', '1:02:05']);
  });

  test('who it goes to', () {
    expect([plusSendLabel('WhatsApp to Ann'), plusSendLabel('Telegram')], ['Send to Ann', 'Send: Telegram']);
  });

  late List<String> asked, did;
  late StreamController<Duration> positions;
  late bool playing;
  late Duration at;
  PlusClipChoice? got;
  var closed = false;

  Future<void> open(WidgetTester tester, {bool film = true, PlusClipWindow w = window, Map<String, Object>? answer}) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    asked = [];
    did = [];
    positions = StreamController.broadcast(sync: true);
    playing = true;
    at = const Duration(seconds: 480);
    got = null;
    closed = false;
    late BuildContext page;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      page = context;
      return const Scaffold(body: SizedBox.expand());
    })));
    unawaited(plusChooseClip(
      page,
      window: w,
      pictures: () async => PlusClipPictures.of(answer ?? all),
      image: (kind, n) {
        asked.add('$kind$n');
        return MemoryImage(_dot);
      },
      player: !film
          ? null
          : PlusClipPlayer(
              isPlaying: () => playing,
              position: () => at,
              positions: positions.stream,
              pause: () async => did.add('pause'),
              resume: () async => did.add('resume'),
              seek: (d) async => did.add('seek ${d.inSeconds}'),
            ),
    ).then((v) {
      got = v;
      closed = true;
    }));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey k, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(k);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('moves both ends by a second and sends just that; the film goes on after', (tester) async {
    await open(tester);
    expect(did, ['pause']);
    expect(find.text('Start 7:31'), findsOneWidget);
    expect(find.text('First line'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight, 4);
    expect(find.text('Start 7:35'), findsOneWidget);
    expect(asked.last, anyOf(startsWith('strip'), startsWith('frame')));
    expect(asked, contains('frame455'));
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowRight, 3); // already at the last second
    await press(tester, LogicalKeyboardKey.arrowLeft, 10);
    expect(find.text('End 7:51'), findsOneWidget);
    expect(find.text('שלום לך'), findsOneWidget);
    expect(find.text('16'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(got, (id: 'x', start: 455, end: 471, to: 'you', picture: false));
    expect(did, ['pause', 'resume']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('down and OK sends the last half minute to the first', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(got, (id: 'x', start: 451, end: 481, to: 'me', picture: false));
  });

  testWidgets('the ends never cross, and holding goes faster', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowRight, 60);
    expect(find.text('Start 8:00'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Start 6:01'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Play it" plays the part, stops at its end, and the film returns to its place', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.select);
    expect(did, ['pause', 'seek 451', 'resume']);
    positions.add(const Duration(seconds: 481)); // the old place, told before the jump
    await tester.pumpAndSettle();
    expect(find.text('OK: stop'), findsOneWidget);
    positions.add(const Duration(seconds: 452));
    positions.add(const Duration(seconds: 470));
    await tester.pumpAndSettle();
    expect(find.text('OK: stop'), findsOneWidget);
    positions.add(const Duration(seconds: 481));
    await tester.pumpAndSettle();
    expect(find.text('OK: stop'), findsNothing);
    expect(did.last, 'pause');
    // Back while it plays only stops it; Back again closes.
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.escape);
    await tester.binding.handlePopRoute(); // the same press, as Android tells it again
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    await tester.pump(const Duration(milliseconds: 500));
    did.clear();
    await press(tester, LogicalKeyboardKey.escape);
    expect(closed, isTrue);
    expect(got, isNull);
    expect(did, ['seek 480', 'resume']);
  });

  testWidgets('a channel has no "Play it"; no pictures and a short window still work', (tester) async {
    await open(
      tester,
      film: false,
      w: const PlusClipWindow(id: 'c', from: 0, to: 7, start: 0, end: 7, targets: [(id: 'me', name: 'A')]),
      answer: {'done': true},
    );
    expect(find.text('Play it'), findsNothing);
    await press(tester, LogicalKeyboardKey.arrowRight, 2);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(got, (id: 'c', start: 2, end: 7, to: 'me', picture: false));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Up turns it into a picture: one handle, where the film was stopped, and back', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(find.text('8:01'), findsOneWidget);
    expect(find.text('Play it'), findsNothing);
    expect(find.text('30'), findsNothing);
    await press(tester, LogicalKeyboardKey.arrowRight, 2); // nothing after the moment it was stopped
    await press(tester, LogicalKeyboardKey.arrowLeft, 10);
    await press(tester, LogicalKeyboardKey.select); // there is no other end to go to
    expect(find.text('7:51'), findsOneWidget);
    expect(find.text('שלום לך'), findsOneWidget);
    expect(asked, contains('frame471'));
    // The video's own ends are as they were.
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(find.text('Start 7:31'), findsOneWidget);
    expect(find.text('End 8:01'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowUp); // from the buttons only back to the strip
    expect(find.text('7:51'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(got, (id: 'x', start: 471, end: 471, to: 'me', picture: true));
    expect(did, ['pause', 'resume']);
    expect(tester.takeException(), isNull);
  });
}
