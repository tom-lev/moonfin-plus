import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/plus/dpad_focus_memory.dart';

/// Four columns by four rows, where Up and Down are moved by the cards
/// themselves, like the library grid does.
void main() {
  late List<FocusNode> nodes;

  Future<void> pump(WidgetTester tester, {required bool fixed}) async {
    nodes = List.generate(16, (i) => FocusNode(debugLabel: 'card $i'));
    addTearDown(() {
      for (final n in nodes) {
        n.dispose();
      }
    });
    final grid = GridView.count(
      crossAxisCount: 4,
      childAspectRatio: 2,
      children: [
        for (var i = 0; i < 16; i++)
          Focus(
            focusNode: nodes[i],
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final step = switch (event.logicalKey) {
                LogicalKeyboardKey.arrowDown => 4,
                LogicalKeyboardKey.arrowUp => -4,
                _ => 0,
              };
              if (step == 0) return KeyEventResult.ignored;
              if (i + step >= 0 && i + step < 16) {
                nodes[i + step].requestFocus();
              }
              return KeyEventResult.handled;
            },
            child: const SizedBox.expand(),
          ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(home: fixed ? PlusDpadFocusMemory(child: grid) : grid),
    );
    nodes[0].requestFocus();
    await tester.pump();
  }

  Future<int> press(WidgetTester tester, String keys) async {
    for (final k in keys.split('')) {
      await tester.sendKeyEvent(switch (k) {
        'L' => LogicalKeyboardKey.arrowLeft,
        'R' => LogicalKeyboardKey.arrowRight,
        'U' => LogicalKeyboardKey.arrowUp,
        _ => LogicalKeyboardKey.arrowDown,
      });
      await tester.pumpAndSettle();
    }
    return nodes.indexWhere((n) => n.hasPrimaryFocus);
  }

  // Flutter 3.50.4 fixed it (3.47.9 went back up to 1), so PlusDpadFocusMemory can go once this has proved itself on the TV.
  testWidgets('Flutter alone stays in the row', (tester) async {
    await pump(tester, fixed: false);
    expect(await press(tester, 'RRDL'), 5);
  });

  testWidgets('a screen that moves the focus itself gets a fresh start too', (
    tester,
  ) async {
    await pump(tester, fixed: true);
    await press(tester, 'RRD');
    FocusManager.instance.primaryFocus!.focusInDirection(
      TraversalDirection.left,
    );
    await tester.pump();
    expect(nodes[5].hasPrimaryFocus, isTrue);
  });

  for (final (keys, card) in [
    ('RRDL', 5),
    ('RRDLL', 4),
    ('RRRDDLL', 9),
    ('RRDDULR', 6),
    ('DRRUL', 1),
    ('RRRLDR', 7),
    ('RRL', 1),
    ('RRRLLLR', 1),
  ]) {
    testWidgets('$keys lands on card $card', (tester) async {
      await pump(tester, fixed: true);
      expect(await press(tester, keys), card);
    });
  }
}
