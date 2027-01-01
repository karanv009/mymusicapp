import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../controllers/app_scope.dart';
import '../core/utils/formatters.dart';
import '../models/track.dart';
import '../models/song_identity.dart';
import '../services/listening.dart';
import '../screens/player_screen.dart';
import 'offline_files.dart';
import 'artwork_image.dart';

class ListeningHome extends StatefulWidget {
  const ListeningHome({super.key});
  @override
  State<ListeningHome> createState() => _ListeningHomeState();
}

class _ListeningHomeState extends State<ListeningHome> {
  Timer? midnight;
  StreamSubscription<bool>? network;
  List<Track> mix = [];
  int day = -1;
  bool online = true;
  int requested = -1;
  List<Track> _offline = [];
  int _offlineDay = -1;
  List<String> _offlineIds = [];

  Future<void> _prepare(AppScope s, int date, List<Track> pool) async {
    await offlineDownloads.ready;
    if (!mounted || day != date || !online) {
      if (requested == date) requested = -1;
      return;
    }
    final lib = s.library;
    final counts = lib.counts;
    final familiar = [...offlineDownloads.saved.values, ...lib.likedTracks, ...lib.recent];
    final artists = <String>{
      for (final t in [...lib.recent, ...lib.likedTracks])
        if (t.isYouTube && t.artistName.trim().isNotEmpty) t.artistName,
      if (lib.preferredGenre != null) lib.preferredGenre!,
      'Hindi indie', 'Punjabi hits', 'Acoustic pop', 'Chill pop', 'Bollywood',
    };
    final knownKeys = {...counts.keys, ...familiar.map(mixKey)};
    final seenTitles = {...counts.keys, ...familiar.map(songIdentity)};
    int freshCount() => pool.where((t) => t.canStream &&
        !knownKeys.contains(mixKey(t)) && !seenTitles.contains(songIdentity(t)))
        .map(songIdentity).toSet().length;
    for (final artist in artists.take(5)) {
      if (!mounted || day != date || !online || freshCount() >= 30 - familiar.length.clamp(0, 15)) break;
      try {
        pool.addAll(await s.sourceRegistry.getRecommendedTracks(genre: artist, limit: 7)
            .timeout(const Duration(seconds: 5)));
      } catch (_) {
        break; // Keep the existing feed usable when discovery is unavailable.
      }
    }
    if (!mounted || day != date || !online) {
      if (requested == date) requested = -1;
      return;
    }
    final result = dailyMix([...familiar, ...pool.where((t) =>
        counts.containsKey(mixKey(t)) || counts.containsKey(songIdentity(t)))],
        pool, counts.keys.toSet(), date, counts);
    setState(() => mix = result);
    if (!lib.demo && result.isNotEmpty) await lib.storeMix(date, result);
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = AppScope.of(context).networkService;
    online = service.isOnline;
    network ??= service.onlineStream.listen((value) {
      if (mounted) setState(() => online = value);
    });
    _schedule();
  }

  void _schedule() {
    midnight?.cancel();
    final now = DateTime.now();
    midnight = Timer(DateTime(now.year, now.month, now.day + 1).difference(now), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void dispose() {
    midnight?.cancel();
    network?.cancel();
    super.dispose();
  }

  List<Track> _today(AppScope s) {
    final now = DateTime.now();
    final date = now.year * 10000 + now.month * 100 + now.day;
    final lib = s.library;
    if (date != day) {
      day = date;
      mix = lib.demo ? [] : lib.mixFor(day);
    }
    final saved = offlineDownloads.saved;
    final local = saved.values.toList();
    if (!online) {
      final ids = local.map(mixKey).toList();
      if (_offlineDay != day || !listEquals(ids, _offlineIds)) {
        _offlineDay = day;
        _offlineIds = ids;
        _offline = dailyMix(local, [], {}, day, {});
      }
      return _offline;
    }
    if (mix.isEmpty && !s.home.isLoading && requested != day) {
      final pool = [...s.home.recommendedTracks, ...s.home.popularTracks];
      if (pool.isEmpty) return dailyMix(local, [], {}, day, {});
      final date = day;
      requested = date;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_prepare(s, date, pool));
      });
    }
    return [
      for (final t in mix)
        if (t.fitsSuggestions &&
            (t.sourceId != 'offline' || local.any((v) => v.id == t.id)))
          saved[t.uniqueKey] ?? t,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(listenable: offlineDownloads, builder: (_, child) {
      final songs = _today(s);
      return Column(children: [
        ValueListenableBuilder<int>(valueListenable: s.player.resumeChanges,
          builder: (_, value, child) {
            final recent = s.library.recent;
            if (recent.isEmpty) return const SizedBox.shrink();
            final t = recent.first;
            final ms = s.library.resumeMs(t);
            if (ms < 5000 || (t.sourceId == 'offline' &&
                !offlineDownloads.saved.values.any((v) => v.id == t.id))) {
              return const SizedBox.shrink();
            }
            final pos = Duration(milliseconds: ms);
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: ArtworkImage(imageUrl: t.artworkUrl, width: 48, height: 48, borderRadius: 9),
              title: const Text('Continue Listening'),
              subtitle: Text('${t.title} · ${Formatters.duration(pos)}', maxLines: 1,
                overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.play_circle_outline),
              onTap: () {
                if (s.player.currentTrack?.uniqueKey != t.uniqueKey) {
                  s.player.playTrack(t, startPosition: pos);
                } else if (!s.player.isPlaying) {
                  s.player.togglePlayPause();
                }
                PlayerScreen.open(context);
              });
          }),
        if (songs.isNotEmpty) Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(colors: [Color(0xff354868), Color(0xff252535)])),
          child: ListTile(
            leading: const Icon(Icons.auto_awesome, color: Color(0xffbfdbff)),
            title: const Text('Your Daily Mix'),
            subtitle: Text('${songs.length} ${songs.length == 1 ? "song" : "songs"} · ${online ? "Made for you" : "Offline"}'),
            trailing: IconButton(tooltip: 'Play Daily Mix', icon: const Icon(Icons.play_circle_fill, size: 34),
              onPressed: () {
                s.player.playQueue(songs, autoFill: false);
                PlayerScreen.open(context);
              }),
            onTap: () => showModalBottomSheet<void>(context: context,
              showDragHandle: true, builder: (sheet) => ListView.builder(
                itemCount: songs.length,
                itemBuilder: (_, i) => ListTile(
                  leading: ArtworkImage(imageUrl: songs[i].artworkUrl, width: 44, height: 44, borderRadius: 8),
                  title: Text(songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(songs[i].artistName, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () {
                    Navigator.pop(sheet);
                    s.player.playQueue(songs, startIndex: i, autoFill: false);
                    PlayerScreen.open(context);
                  }))),
          )),
      ]);
    });
  }
}
