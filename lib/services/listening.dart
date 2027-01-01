import 'dart:math';
import '../models/song_identity.dart';
import '../models/track.dart';

int movedCurrentIndex(int current, int from, int to) {
  if (current == from) return to;
  if (from < current && to >= current) return current - 1;
  if (from > current && to <= current) return current + 1;
  return current;
}

String normalized(String s) => s.toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true), ' ').trim();

int _distance(String a, String b) {
  var row = List.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final next = [i + 1];
    for (var j = 0; j < b.length; j++) {
      next.add(min(min(next[j], row[j + 1]) + 1,
          row[j] + (a[i] == b[j] ? 0 : 1)));
    }
    row = next;
  }
  return row.last;
}

int matchRank(String raw, String label) {
  final q = normalized(raw), text = normalized(label);
  if (q.isEmpty) return raw.trim().isEmpty ? 0 : 9;
  if (text.startsWith(q)) return 0;
  if (text.contains(q)) return 1;
  if (q.length < 4 || q.length > 64) return 9;
  final words = text.split(' ');
  for (final token in q.split(' ')) {
    final limit = token.length < 3 ? 0 : token.length < 7 ? 1 : 2;
    if (!words.any((w) => w.startsWith(token) ||
        ((w.length - token.length).abs() <= limit && _distance(w, token) <= limit))) {
      return 9;
    }
  }
  return 2;
}

List<String> suggestions(String q, Iterable<String> labels) {
  if (q.trim().isEmpty) return [];
  final seen = {normalized(q)};
  final buckets = [<String>[], <String>[], <String>[]];
  for (final label in labels) {
    final key = normalized(label);
    if (key.isEmpty || !seen.add(key)) continue;
    final rank = matchRank(q, label);
    if (rank < 3) buckets[rank].add(label);
    if (buckets.first.length == 5) break;
  }
  return buckets.expand((e) => e).take(5).toList();
}

bool matchesTrack(Track t, String query) => matchRank(query, '${t.title} ${t.artistName}') < 3;

String mixKey(Track t) => t.youtubeVideoId ?? t.uniqueKey;

List<Track> dailyMix(List<Track> familiar, List<Track> candidates,
    Set<String> heard, int day, Map<String, int> plays) {
  final rng = Random(day);
  final ids = <String>{}, titles = <String>{};
  bool accept(Track t) => t.canStream && t.fitsSuggestions && ids.add(mixKey(t)) && titles.add(songIdentity(t));
  final known = familiar.where(accept).toList()..shuffle(rng);
  final artists = known.map((t) => normalized(t.artistName)).toSet();
  final fresh = candidates.where((t) => !heard.contains(mixKey(t)) &&
      !heard.contains(songIdentity(t)) && accept(t)).toList()..shuffle(rng);
  final result = <Track>[];
  for (var i = 0; i < 30; i++) {
    final pool = (i.isEven ? fresh : known);
    final choices = pool.isNotEmpty ? pool : (fresh.isNotEmpty ? fresh : known);
    if (choices.isEmpty) break;
    int score(Track t) {
      final artist = normalized(t.artistName);
      final repeat = result.isNotEmpty && normalized(result.last.artistName) == artist;
      return (repeat ? -100 : 0) + (artists.contains(artist) ? 3 : 0) +
          min(10, plays[mixKey(t)] ?? 0);
    }
    var best = 0;
    for (var j = 1; j < choices.length; j++) {
      if (score(choices[j]) > score(choices[best])) best = j;
    }
    result.add(choices.removeAt(best));
  }
  return result;
}
