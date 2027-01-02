import 'dart:math' as math;

import '../models/track.dart';
import '../services/listening.dart';

String cleanSong(String raw) =>
    normalized(raw)
        .replaceAll('आदत', 'aadat')
        .replaceAll('ज़हर', 'zeher')
        .replaceAll('जहर', 'zeher')
        .replaceAll('आतिफ', 'atif')
        .replaceAll('असलम', 'aslam')
        .replaceAll(RegExp(r'\badat\b'), 'aadat')
        .replaceAll(RegExp(r'\b(zehar|zahar|zehr)\b'), 'zeher')
        .replaceAll(RegExp(r'\blo fi\b'), 'lofi')
        .replaceAll(RegExp(r'\bslow(ed)? (and )?reverb\b'), 'slowed')
        .replaceAll(RegExp(r'\bsped up\b'), 'spedup')
        .replaceAll(RegExp(r'\b8 d\b'), '8d');

const versions = {
  'remix',
  'cover',
  'slowed',
  'reverb',
  'karaoke',
  'mashup',
  'nightcore',
  'live',
  'lofi',
  '8d',
  'acoustic',
  'instrumental',
  'spedup',
  'reprise',
  'unplugged',
  'remake',
  'recreated',
  'reaction',
};
const _labels = {
  'original',
  'official',
  'song',
  'video',
  'audio',
  'version',
  'music',
  'full',
  'hd',
  'lyrics',
  'lyrical',
};

class SongRequest {
  final String raw;
  late final String key, artist;
  late final Set<String> variants;
  late final bool original;
  SongRequest(this.raw) {
    var q = cleanSong(raw);
    final hindi = RegExp(r'^singer (.+?) (?:ka|ki|ke|का|की|के) (.+)$')
        .firstMatch(q);
    if (hindi != null) q = '${hindi[2]} by ${hindi[1]}';
    final parts = q.split(' by ');
    artist = parts.length == 2 ? parts.last : '';
    final tokens = parts.first.split(' ');
    variants = tokens.where(versions.contains).toSet();
    original = tokens.contains('original');
    final words = tokens
        .where((s) => !versions.contains(s) && !_labels.contains(s))
        .join(' ');
    key = words.isEmpty ? parts.first : words;
  }
  String get memory => '$key|$artist|${(variants.toList()..sort()).join(",")}';
  String get search => artist.isNotEmpty
      ? [key, artist, ...variants].join(' ')
      : raw.replaceAll(RegExp(r'\s+by\s+', caseSensitive: false), ' ');
  int score(Track t, {bool allowVariant = false}) {
    if (!t.canStream || key.isEmpty) return -1;
    final title = cleanSong(t.title), channel = cleanSong(t.artistName);
    final words = title.split(' ').toSet(),
        all = {...words, ...channel.split(' ')};
    if (artist.isNotEmpty && !artist.split(' ').every(all.contains)) return -1;
    final match = ' $title '.contains(' $key ');
    final requested = key.split(' ');
    final hindiArtist = RegExp(r'^(.+?) (?:ka|ki|ke|का|की|के) (.+)$')
        .firstMatch(key);
    final singerMatch =
        hindiArtist != null &&
        hindiArtist[1]!.split(' ').every(all.contains) &&
        hindiArtist[2]!.split(' ').every(words.contains);
    if (!match &&
        !singerMatch &&
        (!requested.every(all.contains) || !requested.any(words.contains)))
      return -1;
    final actual = words.intersection(versions);
    if (!variants.every(actual.contains)) return -1;
    final wrong = variants.isEmpty && actual.isNotEmpty;
    if (wrong && (!allowVariant || original)) return -1;
    if (words
        .intersection({
          'interview',
          'trailer',
          'tutorial',
          'review',
          'shorts',
          'podcast',
        })
        .difference(key.split(' ').toSet())
        .isNotEmpty)
      return -1;
    final first = title == key || title.startsWith('$key ');
    final quality =
        words.contains('official') ||
        channel.endsWith(' topic') ||
        words.contains('original');
    return ((match || singerMatch) ? 80 : 40) +
        (first ? 8 : 0) +
        (quality ? 12 : 0) +
        (title == key ? 7 : 0) -
        (wrong ? 39 : 0);
  }
}

typedef Pick = ({Track track, String id, int score});
List<Pick> sortedSongs(
  SongRequest req,
  Iterable<MapEntry<String, Track>> entries, {
  required Map<String, int> plays,
  required Map<String, String> skips,
  String? preferred,
  Set<String> exclude = const {},
  Set<String> downloads = const {},
  Set<String> liked = const {},
  bool local = false,
  bool fallback = false,
}) {
  final ranked = <Pick>[];
  int index = 0;
  for (final e in entries) {
    final order = index++;
    final t = e.value, id = e.key;
    if (exclude.contains(id) || exclude.contains(t.uniqueKey)) continue;
    final base = req.score(t, allowVariant: fallback);
    if (base < 0) continue;
    final count = plays[mixKey(t)] ?? 0;
    final skipped = int.tryParse(skips[t.uniqueKey] ?? '') ?? 0;
    final views = math.min(
      12,
      (math.log(1 + math.max(0, t.playCount)) / math.ln10 * 1.4).floor(),
    );
    final score =
        base +
        (preferred == id ? 140 : 0) +
        (downloads.contains(id)
            ? 26
            : liked.contains(id)
            ? 15
            : 0) +
        math.min(12, count * 2) -
        math.min(40, skipped * 12) +
        (local ? 0 : views + math.max(0, 12 - order * 2));
    ranked.add((track: t, id: id, score: score.toInt()));
  }
  final positions = <String, int>{};
  for (final r in ranked) {
    positions.putIfAbsent(r.id, () => positions.length);
  }
  ranked.sort(
    (a, b) => b.score != a.score
        ? b.score.compareTo(a.score)
        : positions[a.id]!.compareTo(positions[b.id]!),
  );
  return ranked;
}

String? correctionFor(String text, String? last) {
  if (last == null) return null;
  final q = normalized(text);
  if ({
    'ye wala nahi',
    'ye nahi',
    'ye wala nhi',
    'dusra version',
    'dusra version chalao',
    'doosra version chalao',
    'not this one',
    'another version',
    'play another version',
    'ये वाला नहीं',
    'दूसरा वर्जन चलाओ',
  }.contains(q))
    return last;
  final req = SongRequest(last);
  if ({
    'original wala chalao',
    'original wala',
    'play the original',
    'original version',
    'ओरिजिनल वाला चलाओ',
  }.contains(q))
    return '${req.key} original';
  final m = RegExp(r'^(.+?) (?:wala|वाला)(?: chalao| चलाओ)?$').firstMatch(q);
  if (m != null && m[1] != 'ye') {
    final x = m[1]!;
    return versions.contains(x) ? '${req.key} $x' : '${req.key} by $x';
  }
  return null;
}
