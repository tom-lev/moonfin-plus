import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/plus/cast_strip.dart';
import 'package:moonfin/plus/person_panel.dart';

const member = (id: 'p', name: 'Amy Poehler', role: 'Leslie Knope', image: null);

Map<String, dynamic> answer(int titles) => {
  'name': 'Amy Poehler', 'job': 'Actress', 'born': '1971-09-16', 'died': null, 'age': 55, 'place': 'Newton, Massachusetts, USA',
  'bio': 'She is an actress. ' * 40,
  'titles': [
    for (var i = 0; i < titles; i++)
      {'type': i == 1 ? 'tv' : 'movie', 'tmdbId': i, 'title': 'A Rather Long Title Number $i', 'poster': null, 'year': '2015',
       'role': i == 2 ? '' : 'Someone With A Long Name', 'rating': i == 3 ? null : 8, 'itemId': i == 1 ? 'jf1' : null},
  ],
};

void main() {
  test('the days under the photo', () {
    expect(plusBornLines('1971-09-16', '', 55, 'Newton'), 'Sep 16, 1971 (age 55)\nNewton');
    expect(plusBornLines('1941-01-06', '2007-05-02', 66, ''), 'Jan 6, 1941\nDied May 2, 2007 (age 66)');
    expect(plusBornLines('', '', null, ''), '');
  });

  for (final size in const [Size(960, 540), Size(1280, 720)]) {
    testWidgets('walks the titles, OK gives one back, Back returns to the strip ($size)', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext page;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
        page = context;
        return const Scaffold(body: SizedBox.expand());
      })));
      final chosen = <int?>[], asked = <String>[];
      plusShowCastStrip(page, [member], onChosen: asked.add, onOpen: (strip, id) async {
        final t = await plusShowPerson(strip, member, playing: 'Parks', load: (_) async => PlusPerson.of(answer(7)));
        chosen.add(t?.tmdbId);
      });
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(asked, ['p']);
      Future<void> press(LogicalKeyboardKey k, [int times = 1]) async {
        for (var i = 0; i < times; i++) {
          await tester.sendKeyEvent(k);
        }
        await tester.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.select);
      expect(find.byType(PlusPersonPanel), findsOneWidget);
      expect(find.text('Actress  ·  Leslie Knope in Parks'), findsOneWidget);
      expect(find.text('On your server'), findsOneWidget);
      expect(find.text('–'), findsOneWidget);
      expect(tester.takeException(), isNull); // nothing spills over
      await press(LogicalKeyboardKey.arrowRight, 9);
      expect(tester.getRect(find.text('A Rather Long Title Number 6')).right, lessThanOrEqualTo(size.width));
      await press(LogicalKeyboardKey.select);
      expect(chosen, [6]);
      expect(find.byType(PlusCastStrip), findsOneWidget);
      await press(LogicalKeyboardKey.select);
      await press(LogicalKeyboardKey.escape);
      expect(chosen, [6, null]);
      expect(find.byType(PlusCastStrip), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('nothing known: says so, and OK does nothing', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PlusPersonPanel(member: member, playing: '', person: Future.value()))));
    await tester.pumpAndSettle();
    expect(find.text('Nothing more is known'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(PlusPersonPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
