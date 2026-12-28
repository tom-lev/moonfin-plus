import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/plus/quiet_note.dart';

void main() {
  testWidgets('a note goes away by itself, and a new one takes its place', (tester) async {
    late OverlayState overlay;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      overlay = Overlay.of(context);
      return const SizedBox();
    })));
    PlusQuietNote.show(overlay, 'Saving…');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saving…'), findsOneWidget);
    PlusQuietNote.show(overlay, 'Sent');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saving…'), findsNothing);
    expect(find.text('Sent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Sent'), findsNothing);
  });
}
