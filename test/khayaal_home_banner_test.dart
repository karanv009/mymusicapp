import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/models/track.dart';
import '../lib/widgets/listening_home.dart';

void main() {
  const song = Track(id: 'demo', sourceId: 'preview',
    title: 'A long song title on a small phone screen',
    artistName: 'Artist', duration: Duration(minutes: 4));

  testWidgets('Compact banner shows real progress and handles taps', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
      width: 280,
      child: HomeBanner(track: song, label: 'Continue Listening',
        position: const Duration(minutes: 1), onPlay: () => taps++),
    ))));
    expect(tester.takeException(), isNull);
    final bar = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(bar.value, .25);
    await tester.tap(find.byType(HomeBanner));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('Featured track has no invented playback progress', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      HomeBanner(track: song, label: 'Featured', onPlay: () {}))));
    expect(find.text(song.title), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
