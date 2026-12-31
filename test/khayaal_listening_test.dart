import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/services/listening.dart';
import 'package:music_app/services/storage_service.dart';
import 'package:music_app/models/track.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track song(int i) => Track(id: '$i', title: 'Song $i', sourceId: 'newpipe',
  artistName: 'Artist ${i % 7}', duration: const Duration(minutes: 4));

void main() {
  test('every drag position preserves the playing entry including end drops', () {
    for (int size = 1; size <= 12; size++) {
      for (int from = 0; from < size; from++) {
        for (int gap = 0; gap <= size; gap++) {
          final to = gap > from ? gap - 1 : gap;
          final items = List.generate(size, (i) => i);
          items.insert(to, items.removeAt(from));
          for (int active = 0; active < size; active++) {
            expect(items[movedCurrentIndex(active, from, to)], active);
          }
        }
      }
    }
  });
  test('daily mix splits 50/50 and is stable on the same date', () {
    final known = List.generate(23, song);
    final pool = List.generate(70, song);
    final heard = known.map(mixKey).toSet();
    List<Track> build() => dailyMix(known, pool, heard, 20261231, {});
    final songs = build();
    expect(songs.map(mixKey).toSet().length, 30);
    expect(songs.where((t) => !heard.contains(mixKey(t))).length, 15);
    expect(build(), songs);
  });
  test('small library stays unique and excludes heard discoveries', () {
    final songs = dailyMix([song(1)], [song(1), song(2), song(3)], {mixKey(song(2))}, 1, {});
    expect(songs.map(mixKey).toSet(), {mixKey(song(1)), mixKey(song(3))});
  });
  test('suggestions handle typos, prefix ranking and case', () {
    expect(suggestions('kesarriya', ['Kesariya', 'KESARIYA']), ['Kesariya']);
    expect(matchRank('arjit sing', 'Arijit Singh'), 2);
    expect(suggestions('tum', ['Ho Tum', 'Tum Mile']).first, 'Tum Mile');
    expect(matchesTrack(song(4), 'artist 4'), isTrue);
  });
  test('checkpoint survives storage reopening and clears on completion', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await StorageService.create();
    await store.checkpoint(song(1), 102000);
    final other = await StorageService.create();
    expect(other.resumeMs(song(1)), 102000);
    expect(other.resumeMs(song(2)), 0);
    await other.checkpoint(song(1), 0);
    expect(other.resumeMs(song(1)), 0);
  });
}
