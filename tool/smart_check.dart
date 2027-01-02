import '../lib/models/track.dart';
import '../lib/models/song_identity.dart';
import '../lib/voice/song_match.dart';

Track song(
  String id,
  String title, {
  String artist = 'Atif Aslam',
  int views = 0,
}) => Track(
  id: id,
  sourceId: 'newpipe',
  title: title,
  artistName: artist,
  playCount: views,
  duration: const Duration(minutes: 4),
);
int passed = 0;
void check(bool ok, String reason) {
  if (!ok) throw StateError(reason);
  passed++;
}

void main() {
  final t = song('a', 'Aadat (Official Video)', views: 9000000);
  final alt = song('b', 'Aadat (Official Video)', artist: 'Other', views: 300);
  final slow = song('c', 'Aadat Slowed + Reverb', views: 500000000);
  final recent = uniqueHistory([
    t,
    t,
    alt,
    ...List.generate(72, (i) => song('id$i', 'Track $i')),
  ]);
  check(recent.length == 50, '50 unique songs');
  check(
    recent.first.id == 'a' && recent[1].id == 'b' && recent.last.id == 'id47',
    'newest and artist order',
  );
  check(
    uniqueHistory([recent.last, ...recent]).first.id == 'id47',
    'replay moves to front',
  );
  String? top(
    String name,
    List<Track> songs, {
    String? preferred,
    Set<String> exclude = const {},
    Set<String> downloaded = const {},
    Map<String, String> skips = const {},
    bool fallback = false,
  }) => sortedSongs(
    SongRequest(name),
    songs.map((s) => MapEntry(s.uniqueKey, s)),
    plays: {},
    skips: skips,
    preferred: preferred,
    exclude: exclude,
    downloads: downloaded,
    fallback: fallback,
  ).firstOrNull?.track.id;
  check(
    top('aadat', [slow, alt, t], downloaded: {slow.uniqueKey}) == 'a',
    'popularity and wrong local version',
  );
  check(top('aadat slowed', [t, slow]) == 'c', 'explicit version');
  check(
    top('aadat by atif aslam', [alt, t], preferred: alt.uniqueKey) == 'a',
    'explicit singer',
  );
  check(top('aadat by atif aslam', [alt]) == null, 'no singer substitution');
  check(top('आदत', [t]) == 'a', 'Hindi title');
  check(
    top('aadat', [alt, t], preferred: alt.uniqueKey) == 'b',
    'remember choice',
  );
  check(top('aadat', [alt, t], exclude: {t.uniqueKey}) == 'b', 'exclude last');
  check(top('aadat', [t, alt], skips: {t.uniqueKey: '2'}) == 'b', 'early skip');
  check(
    top('aadat', [t, alt], downloaded: {alt.uniqueKey}) == 'b',
    'download priority',
  );
  check(top('aadat', [slow], fallback: true) == 'c', 'offline fallback');
  check(
    top('aadat original', [slow], fallback: true) == null,
    'strict original',
  );
  check(
    top('zeher', [song('x', 'Zeher remix'), song('y', 'Zehar')]) == 'y',
    'zeher',
  );
  check(correctionFor('ye wala nahi', 'Aadat') == 'Aadat', 'correction');
  check(
    correctionFor('Atif wala chalao', 'Aadat') == 'aadat by atif',
    'artist correction',
  );
  check(
    correctionFor('original wala chalao', 'Aadat slowed') == 'aadat original',
    'original correction',
  );
  check(
    top('aadat', [song('x', 'Aadat'), song('y', 'Aadat')]) == 'x',
    'search order',
  );
  check(top('aadat', [song('x', 'Aadat trailer')]) == null, 'no trailers');
  check(top('Atif Aslam ka Aadat', [alt, t]) == 'a', 'Hindi singer request');
  check(top('Aadat by Jal', [alt, t]) == null, 'strict artist match');
  print('PASS $passed history, voice ranking and correction checks');
}
