import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/plus/film_opening.dart';
import 'package:playback_core/playback_core.dart';

AggregatedItem item(Map<String, dynamic> raw) => AggregatedItem(id: 'i', serverId: 's', rawData: raw);

void main() {
  final film = item({'Type': 'Movie', 'Name': 'American Psycho', 'ProductionYear': 2000, 'RunTimeTicks': 61200000000});
  final episode = item({'Type': 'Episode', 'Name': 'Pawnee Zoo', 'SeriesName': 'Parks and Recreation', 'ParentIndexNumber': 2, 'IndexNumber': 1, 'RunTimeTicks': 13200000000});

  test('what it says under the name', () {
    expect(plusOpeningLine(film), '2000  ·  1h 42m');
    expect(plusOpeningLine(episode), 'Season 2, Episode 1  ·  22m');
    expect(plusOpeningLine(item({'Type': 'Episode', 'ParentIndexNumber': 0, 'IndexNumber': 3})), 'Special 3');
    expect(plusOpeningLine(item({'Type': 'Movie'})), '');
  });

  int full(WidgetTester tester) => tester
      .widgetList<Container>(find.byType(Container))
      .where((c) => (c.decoration as BoxDecoration?)?.color == Colors.white)
      .length;

  testWidgets('the lines fill as the start goes on, and nothing moves in between', (tester) async {
    final read = StreamController<Duration>.broadcast(sync: true);
    addTearDown(read.close);
    Future<void> at(PlaybackBringupPhase phase, AggregatedItem? i) => tester.pumpWidget(
      MaterialApp(home: PlusFilmOpening(item: i, phase: phase, buffered: read.stream, backdrop: (_) => null)),
    );
    await at(PlaybackBringupPhase.preparing, null);
    expect(full(tester), 0);
    read.add(const Duration(minutes: 5)); // of the film before
    await at(PlaybackBringupPhase.resolving, episode);
    expect(full(tester), 1);
    expect(find.text('Parks and Recreation'), findsOneWidget); // no logo: its name
    expect(find.text('Pawnee Zoo'), findsOneWidget);
    await at(PlaybackBringupPhase.opening, episode);
    expect(full(tester), 2);
    read.add(const Duration(seconds: 3));
    await tester.pump();
    expect(full(tester), 3);
    await at(PlaybackBringupPhase.opening, episode);
    expect(full(tester), 3);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });
}
