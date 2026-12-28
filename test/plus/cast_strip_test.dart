import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/l10n/app_localizations_en.dart';
import 'package:moonfin/plus/cast_strip.dart';

void main() {
  test('only the cast, in the credits order, without repeated roles', () {
    final cast = plusCastOf(
      [
        {'Id': '1', 'Name': 'Ann', 'Role': 'Ann', 'Type': 'Actor', 'PrimaryImageTag': 't'},
        {'Id': '2', 'Name': 'Bob', 'Role': 'Joe', 'Type': 'Actor'},
        {'Id': '3', 'Name': 'Cat', 'Role': 'Jimmy (Guest Star)', 'Type': 'GuestStar'},
        {'Id': '4', 'Name': 'Dan', 'Role': 'Guest Star', 'Type': 'GuestStar'},
        {'Id': '5', 'Name': 'Eve', 'Type': 'Director'},
        {'Id': '2', 'Name': 'Bob', 'Role': 'Joe', 'Type': 'Actor'},
      ],
      l10n: AppLocalizationsEn(),
      image: (id, tag) => '$id-$tag',
    );
    expect([for (final c in cast) (c.name, c.role, c.image)], [
      ('Ann', '', '1-t'),
      ('Bob', 'Joe', null),
      ('Cat', 'Jimmy', null),
      ('Dan', '', null),
    ]);
  });

  testWidgets('arrows walk the strip, OK opens the one chosen, Back closes', (tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final opened = <String>[];
    late BuildContext page;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      page = context;
      return const Scaffold(body: SizedBox.expand());
    })));
    plusShowCastStrip(
      page,
      [for (var i = 0; i < 12; i++) (id: '$i', name: i == 3 ? 'A Very Long Name That Never Ends At All' : 'Name $i', role: 'Role', image: null)],
      onOpen: (_, id) => opened.add(id),
    );
    await tester.pumpAndSettle();
    final strip = tester.getRect(find.byType(PlusCastStrip));
    expect(strip.bottom, 540);
    expect(strip.width, 960);
    expect(strip.height, closeTo(256, 1));

    Future<void> press(LogicalKeyboardKey k, [int times = 1]) async {
      for (var i = 0; i < times; i++) {
        await tester.sendKeyEvent(k);
      }
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowRight, 7);
    await press(LogicalKeyboardKey.select);
    expect(tester.getRect(find.text('Name 7')).left, inInclusiveRange(0, 900));
    await press(LogicalKeyboardKey.arrowRight, 9);
    await press(LogicalKeyboardKey.select);
    expect(tester.getRect(find.text('Name 11')).right, lessThanOrEqualTo(960));
    await press(LogicalKeyboardKey.arrowLeft, 20);
    await press(LogicalKeyboardKey.select);
    expect(opened, ['0', '7', '11', '0']);

    await press(LogicalKeyboardKey.escape);
    expect(find.byType(PlusCastStrip), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
