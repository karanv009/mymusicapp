import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/models/song_identity.dart';
import 'package:music_app/models/track.dart';
import 'package:music_app/services/artwork_cache.dart';

void main() {
  test('Only positive durations up to and including ten minutes qualify', () {
    expect(ArtworkCache.allowsAudio(Duration.zero), isFalse);
    expect(ArtworkCache.allowsAudio(const Duration(minutes: 10)), isTrue);
    expect(ArtworkCache.allowsAudio(
        const Duration(minutes: 10, milliseconds: 1)), isFalse);
  });

  test('History keeps the newest 100 unique songs', () {
    final songs = List.generate(105, (i) => Track(id: '$i', sourceId: 'catalog',
        title: 'Song $i', artistName: 'Artist'));
    final history = uniqueHistory([songs.last, ...songs]);
    expect(history, hasLength(100));
    expect(history.first.id, '104');
    expect(history.last.id, '98');
  });

  test('Audio shares the artwork budget, expires and clears safely', () async {
    final root = await Directory.systemTemp.createTemp('khayaal-replay-');
    addTearDown(() async { await root.delete(recursive: true); });
    final cache = ArtworkCache(directory: root, limit: 8,
        freeSpace: () async => 2000000000);
    const duration = Duration(minutes: 3);
    File fixture(String key) {
      final digest = sha256.convert(utf8.encode('audio:$key'));
      return File('${root.path}/$digest.3.mp3')..writeAsBytesSync([1, 2, 3]);
    }
    final saved = File('${root.path}/download.mp3')..writeAsBytesSync([7]);
    final fresh = fixture('fresh');
    fixture('old').setLastModifiedSync(DateTime.now().subtract(const Duration(days: 8)));
    await cache.maintain();
    expect(cache.size.value, 3);
    expect(await cache.replay('old', duration), isNull);
    expect(await cache.replay('fresh', duration), fresh.uri);
    expect(await cache.replay('fresh', const Duration(minutes: 11)), isNull);
    await cache.maintain(clear: true);
    expect(await cache.replay('fresh', duration), isNull);
    expect(cache.size.value, 0);
    expect(saved.existsSync(), isTrue);
  });
}
