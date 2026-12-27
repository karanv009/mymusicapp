import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/models/track.dart';
import 'package:music_app/widgets/offline_files.dart';

void main() {
  const track = Track(id: 'abc', sourceId: 'newpipe', title: 'Test',
      artistName: 'Test', initialStreamUrl: 'https://example.invalid/play');
  test('streaming alone does not grant a download', () {
    expect(downloadUri(track, catalog: const {}), isNull);
    expect(downloadUri(track, catalog: const {
      'other:abc': 'https://example.invalid/file.mp3',
    }), isNull);
  });
  test('only accept explicit HTTPS files for this source and ID', () {
    const link = 'https://example.invalid/owned.mp3';
    expect(downloadUri(track, catalog: {track.uniqueKey: link}), Uri.parse(link));
    for (final invalid in ['file:///tmp/song', 'http://example.invalid/song',
      'https://name@example.invalid/song', 'https:///song']) {
      expect(downloadUri(track, catalog: {track.uniqueKey: invalid}), isNull);
    }
  });
}
