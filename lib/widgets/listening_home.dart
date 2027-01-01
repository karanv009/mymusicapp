import '../core/theme/app_theme.dart';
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
    return ListenableBuilder(
      listenable: Listenable.merge([offlineDownloads, s.home, s.library]),
      builder: (_, child) {
        final saved = offlineDownloads.saved;
        final ids = saved.values.map((t) => t.id).toSet();
        List<Track> eligible(Iterable<Track> tracks) {
          final seen = <String>{};
          return tracks.map((t) => saved[t.uniqueKey] ?? t).where((t) =>
              t.fitsSuggestions && (ids.contains(t.id) ||
              (online && t.sourceId != 'offline' && t.canStream)) &&
              seen.add(songIdentity(t))).toList();
        }
        final daily = eligible(_today(s));
        final counts = s.library.counts;
        final repeat = eligible(s.library.recent);
        repeat.sort((a,b) => (counts[mixKey(b)] ?? 0).compareTo(counts[mixKey(a)] ?? 0));
        final soft = RegExp(r'\b(night|slow|chill|acoustic|lo[ -]?fi|mellow|moonlight|soft|sleep)\b',
            caseSensitive: false);
        final night = eligible([...daily, ...repeat, ...s.home.recommendedTracks,
          ...s.home.popularTracks, ...saved.values].where((t) =>
            soft.hasMatch('${t.title} ${t.genre} ${t.mood}')));
        final favourites = eligible(s.library.likedTracks);
        final groups = <String,List<Track>>{
          if (daily.isNotEmpty) 'Daily Mix': daily,
          if (repeat.isNotEmpty) 'On Repeat': repeat.take(15).toList(),
          if (night.isNotEmpty) 'Late Night': night
          else if (favourites.isNotEmpty) 'Favourites': favourites,
        };
        if (groups.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16,18,16,8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Made for You', style: AppTheme.editorial),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final entry in groups.entries)
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _MixTile(label: entry.key, songs: entry.value))),
              for (var i = groups.length; i < 3; i++) const Spacer(),
            ]),
          ]),
        );
      },
    );
  }
}

class _MixTile extends StatelessWidget {
  const _MixTile({required this.label, required this.songs});
  final String label;
  final List<Track> songs;

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    void play(int i) {
      player.playQueue(songs, startIndex: i, autoFill: false);
      PlayerScreen.open(context);
    }
    return InkWell(
      borderRadius: BorderRadius.circular(13),
      onTap: () => showModalBottomSheet<void>(
        context: context, showDragHandle: true,
        builder: (sheet) => SafeArea(child: ListView.builder(
          itemCount: songs.length,
          itemBuilder: (_, i) => ListTile(
            leading: ArtworkImage(imageUrl: songs[i].artworkUrl, width: 44, height: 44, borderRadius: 8),
            title: Text(songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(songs[i].artistName, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () {
              Navigator.pop(sheet);
              play(i);
            },
          ),
        )),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(aspectRatio: 1, child: Stack(fit: StackFit.expand, children: [
          ArtworkImage(imageUrl: songs.first.artworkUrl),
          Align(alignment: Alignment.bottomRight, child: IconButton(
            tooltip: 'Play $label', onPressed: () => play(0),
            icon: const CircleAvatar(radius: 15, backgroundColor: AppTheme.textPrimary,
              child: Icon(Icons.play_arrow_rounded, color: AppTheme.background, size: 22)),
          )),
        ])),
        const SizedBox(height: 6),
        Text(label, style: AppTheme.songTitle.copyWith(fontSize: 15, fontStyle: FontStyle.italic)),
      ]),
    );
  }
}

class ResumeBanner extends StatelessWidget {
  const ResumeBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.player;
    final demo = s.library.demo;
    return ListenableBuilder(
      listenable: demo ? p : Listenable.merge([p.resumeChanges, s.library, s.home, offlineDownloads]),
      builder: (_, child) {
        final saved = offlineDownloads.saved;
        final recent = demo ? [if (p.currentTrack != null) p.currentTrack!] : s.library.recent;
        for (final t in recent.take(1)) {
          if (!t.fitsSuggestions) continue;
          final pos = demo ? p.position : Duration(milliseconds: s.library.resumeMs(t));
          if (pos.inSeconds < 5 || (t.duration > Duration.zero && pos >= t.duration)) continue;
          if ((t.sourceId == 'offline' || !s.networkService.isOnline) &&
              !saved.containsKey(t.uniqueKey) && !saved.values.any((v) => v.id == t.id)) continue;
          return HomeBanner(track: t, position: pos, label: 'Continue Listening',
            onPlay: () {
              if (p.currentTrack?.uniqueKey != t.uniqueKey) {
                p.playTrack(t, startPosition: pos);
              } else if (!p.isPlaying) {
                p.togglePlayPause();
              }
              PlayerScreen.open(context);
            });
        }
        final pool = (s.networkService.isOnline
            ? [...s.home.popularTracks, ...s.home.recommendedTracks].where((t) => t.canStream)
            : saved.values).where((t) => t.fitsSuggestions).toList();
        if (pool.isEmpty) return const SizedBox.shrink();
        return HomeBanner(track: pool.first, label: s.networkService.isOnline ? 'Featured' : 'Offline',
          onPlay: () {
            p.playTrack(pool.first);
            PlayerScreen.open(context);
          });
      },
    );
  }
}

class HomeBanner extends StatelessWidget {
  const HomeBanner({super.key, required this.track, required this.label,
    required this.onPlay, this.position});
  final Track track;
  final String label;
  final VoidCallback onPlay;
  final Duration? position;

  @override
  Widget build(BuildContext context) {
    final elapsed = position;
    final total = track.duration;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: ClipRRect(borderRadius: BorderRadius.circular(16),
        child: Stack(children: [
          Positioned.fill(child: ArtworkImage(imageUrl: track.artworkUrl, borderRadius: 0)),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xf5101116), Color(0xbe101116), Color(0x66101116)],
              stops: [0, .56, 1])))),
          Padding(padding: const EdgeInsets.all(16), child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: Color(0xffe6c485), fontWeight: FontWeight.w600, fontSize: 12)),
              const SizedBox(height: 6),
              Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: AppTheme.editorial.copyWith(fontSize: 21)),
              Text(track.artistName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: AppTheme.songDetails.copyWith(color: Colors.white70)),
              if (elapsed != null && total.inMilliseconds > 0) ...[
                const SizedBox(height: 9),
                LinearProgressIndicator(value: (elapsed.inMilliseconds / total.inMilliseconds).clamp(0.0,1.0).toDouble(),
                  minHeight: 3, color: AppTheme.textPrimary, backgroundColor: Colors.white24),
                const SizedBox(height: 4),
                Text('${Formatters.duration(elapsed)} / ${Formatters.duration(total)}',
                    style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ])),
            const SizedBox(width: 20),
            const CircleAvatar(backgroundColor: AppTheme.textPrimary, radius: 21,
              child: Icon(Icons.play_arrow_rounded, color: AppTheme.background, size: 28)),
          ])),
          Positioned.fill(child: Material(color: Colors.transparent,
            child: InkWell(onTap: onPlay, child: Semantics(button: true, label: 'Play ${track.title}')))),
        ]),
      ),
    );
  }
}
