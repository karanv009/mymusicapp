import 'song_match.dart';
import '../controllers/app_scope.dart';
import '../models/track.dart';
import '../widgets/offline_files.dart';
import 'command.dart';

int rankSong(String query, Track t) {
  if (!t.canStream) return 0;
  final title = normalize(t.title);
  final artist = normalize(t.artistName);
  final parts = normalize(query).split(' by ');
  final key = parts.first;
  if (key.isEmpty ||
      (parts.length > 1 && !'$artist $title'.contains(parts.last)))
    return 0;
  if (title == key) return 100;
  final tokens = title.split(RegExp(r'[^a-z0-9\u0900-\u097f]+')).toSet();
  if (!key.split(' ').every(tokens.contains)) return 0;
  final variant = [
    'remix',
    'cover',
    'slowed',
    'reverb',
    'karaoke',
    'mashup',
  ].any((v) => tokens.contains(v) && !key.contains(v));
  return (title.startsWith(key) ? 85 : 65) - (variant ? 40 : 0);
}

int? targetIndex(String name, List<Track> queue, int current) {
  if (current < 0 || current >= queue.length) return null;
  if ([
    'this',
    'current',
    'this song',
    'current song',
    'isko',
    'इसे',
  ].contains(name))
    return current;
  const positions = {
    'next': 1,
    'the next song': 1,
    'next song': 1,
    'agla gaana': 1,
    'agla gana': 1,
    'अगला गाना': 1,
    'first': 1,
    'second': 2,
    'second song': 2,
    'third': 3,
    'third song': 3,
    'teesra wala': 3,
  };
  final pos = positions[name] ?? int.tryParse(name);
  if (pos != null)
    return pos > 0 && current + pos < queue.length ? current + pos : null;
  final matches = [
    for (var i = current + 1; i < queue.length; i++)
      if (rankSong(name, queue[i]) >= 65) i,
  ];
  return matches.length == 1 ? matches.single : null;
}

class SongResolver {
  final AppScope scope;
  SongResolver(this.scope);
  Future<Pick?> choose(
    String name, {
    Set<String> exclude = const {},
    String? rememberAs,
  }) async {
    await offlineDownloads.ready;
    final req = SongRequest(name);
    final lib = scope.library;
    final counts = lib.counts, skips = lib.voiceSkips;
    final preferred = lib.preferredVoice(rememberAs ?? req.memory);
    final downloads = offlineDownloads.saved;
    final liked = lib.likedTracks.map((t) => t.uniqueKey).toSet();
    final locals = <String, Track>{
      for (final t in lib.recent) t.uniqueKey: t,
      for (final t in lib.likedTracks) t.uniqueKey: t,
      ...downloads,
    };
    final seen = <String>{...exclude};
    for (final e in downloads.entries) {
      if (seen.contains(e.key) || seen.contains(e.value.uniqueKey)) {
        seen.addAll([e.key, e.value.uniqueKey]);
      }
    }
    List<Pick> rank(
      Map<String, Track> tracks, {
      bool local = false,
      bool fallback = false,
    }) => sortedSongs(
      req,
      tracks.entries,
      plays: counts,
      skips: skips,
      preferred: preferred,
      downloads: downloads.keys.toSet(),
      liked: liked,
      exclude: seen,
      local: local,
      fallback: fallback,
    );
    final local = rank(locals, local: true);
    final cached = <String, bool>{};
    Future<bool> available(Track t) async {
      if (await offlineDownloads.findCompleteLocalTrack(t) != null) return true;
      if (t.sourceId == 'device') return true;
      if (t.sourceId == 'offline') return false;
      return cached[t.uniqueKey] ??= await recentAudio.replay(t) != null;
    }

    final online = scope.networkService.isOnline;
    for (final pick in local) {
      if (online &&
          preferred != null &&
          !seen.contains(preferred) &&
          pick.id != preferred)
        continue;
      if (online &&
          pick.id != preferred &&
          (req.score(pick.track) < 80 ||
              (int.tryParse(skips[pick.track.uniqueKey] ?? '0') ?? 0) >= 2))
        continue;
      if (await available(pick.track)) return pick;
      if (online &&
          pick.track.sourceId != 'offline' &&
          (pick.id == preferred ||
              liked.contains(pick.id) ||
              req.score(pick.track) >= 95))
        return pick;
    }
    var unavailable = !online;
    final results = <String, Track>{};
    if (online) {
      try {
        final list = await scope.sourceRegistry
            .searchTracks(req.search, limit: 7)
            .timeout(const Duration(seconds: 8));
        for (final t in list) {
          results[t.uniqueKey] = t;
        }
      } catch (_) {
        unavailable = true;
      }
    }
    if (!unavailable) {
      for (final e in locals.entries) {
        if (e.value.sourceId != 'offline' || await available(e.value))
          results.putIfAbsent(e.key, () => e.value);
      }
      return rank(results).firstOrNull;
    }
    for (final pick in rank(locals, local: true, fallback: true)) {
      if (await available(pick.track)) return pick;
    }
    return null;
  }

  Future<Track?> find(String name) async => (await choose(name))?.track;

  static String? _last, _track;
  static DateTime? _until;
  static final _attempted = <String>{};
  static void clearSession() {
    _last = null;
    _track = null;
    _until = null;
    _attempted.clear();
  }

  String? correction(String words) {
    if (_until?.isAfter(DateTime.now()) != true ||
        scope.player.currentTrack?.uniqueKey != _track)
      return null;
    return correctionFor(words, _last);
  }

  Future<bool> direct(
    String query,
    bool Function() active, {
    bool correction = false,
  }) async {
    final p = scope.player;
    final previous = p.currentTrack;
    final index = p.currentIndex;
    final root = correction ? _last ?? query : query;
    final memory = SongRequest(root).memory;
    final pick = await choose(
      query,
      exclude: correction ? {..._attempted} : const {},
      rememberAs: memory,
    );
    if (pick == null ||
        !active() ||
        !identical(p.currentTrack, previous) ||
        index != p.currentIndex)
      return false;
    await p.playQueue([pick.track], autoFill: true);
    if (p.currentTrack?.uniqueKey != pick.track.uniqueKey) return false;
    if (!correction) clearSession();
    _last = root;
    _track = pick.track.uniqueKey;
    _attempted.addAll([pick.id, pick.track.uniqueKey]);
    _until = DateTime.now().add(const Duration(minutes: 10));
    if (correction) await scope.library.preferVoice(memory, pick.id);
    return true;
  }

  Future<List<Track?>> resolve(
    List<String> names,
    bool Function() active,
  ) async {
    await offlineDownloads.ready;
    final results = List<Track?>.filled(names.length, null);
    var index = 0;
    Future<void> worker() async {
      while (active() && index < names.length) {
        final i = index++;
        results[i] = await find(names[i]);
      }
    }

    await Future.wait([worker(), worker()]);
    return results;
  }
}
