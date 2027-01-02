import 'dart:async';
import '../widgets/listening_home.dart';
import '../widgets/shimmer_placeholder.dart';
import '../widgets/mini_player.dart';
import 'player_screen.dart';
import 'package:flutter/material.dart';
import '../controllers/app_scope.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../core/utils/playback_router.dart';
import '../models/music_collection.dart';
import '../models/track.dart';
import '../widgets/artwork_image.dart';
import '../widgets/collection_card.dart';
import '../widgets/error_state_view.dart';
import '../widgets/track_options_sheet.dart';
import '../widgets/track_tile.dart';
import 'collection_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String mood = 'All';
  Future<List<Track>>? results;
  Timer? clock;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  void _tick() {
    final now = DateTime.now();
    clock = Timer(DateTime(now.year,now.month,now.day,now.hour+1).difference(now), () {
      if (mounted) {
        setState(() {});
        _tick();
      }
    });
  }

  @override
  void dispose() {
    clock?.cancel();
    super.dispose();
  }

  void choose(String label) {
    final scope = AppScope.of(context);
    setState(() {
      mood = label;
      results = label == 'All' ? null : scope.sourceRegistry
          .getRecommendedTracks(genre: label, limit: 12)
          .timeout(const Duration(seconds: 12));
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    // Playback position ticks should not rebuild the entire home feed.
    return ListenableBuilder(
      listenable: Listenable.merge([scope.home, scope.library]),
      builder: (context, _) {
        final home = scope.home;
        final recent = scope.library.recent.where((t) => t.fitsSuggestions).toList();
        final recommended = home.recommendedTracks.where((t) => t.fitsSuggestions).take(7).toList();
        final trending = home.popularTracks.where((t) => t.fitsSuggestions).toList();
        final hour = DateTime.now().hour;
        return RefreshIndicator(
          color: AppTheme.primarySoft,
          backgroundColor: AppTheme.surfaceElevated,
          onRefresh: () => home.load(refresh: true),
          child: CustomScrollView(
            key: const PageStorageKey('home'),
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 15, 18, 6),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(Formatters.greetingForHour(hour),
                        style: AppTheme.editorial.copyWith(fontSize: 26)),
                    const SizedBox(height: 4),
                    Text(MaterialLocalizations.of(context).formatFullDate(DateTime.now()),
                        style: AppTheme.songDetails),
                  ])),
                  Icon(hour < 5 || hour >= 17 ? Icons.nightlight_round :
                      hour < 12 ? Icons.wb_twilight_rounded : Icons.graphic_eq_rounded,
                      color: const Color(0xffe6c485), size: 29),
                ]),
              )),
              SliverToBoxAdapter(child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  for (final label in ['All','Chill','Romantic','Workout','Focus','Party'])
                    Padding(padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(label), selected: label == mood,
                        showCheckmark: false, selectedColor: AppTheme.textPrimary,
                        backgroundColor: AppTheme.navigationBackground,
                        side: const BorderSide(color: AppTheme.divider),
                        shape: const StadiumBorder(),
                        labelStyle: TextStyle(fontSize: 13,
                          color: label == mood ? AppTheme.background : AppTheme.textPrimary),
                        onSelected: (_) => choose(label))),
                ]),
              )),
              if (results != null)
                SliverToBoxAdapter(child: FutureBuilder<List<Track>>(
                  key: ValueKey(mood), future: results,
                  builder: (_, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(padding: EdgeInsets.all(18), child: LinearProgressIndicator());
                    }
                    final songs = snapshot.data?.where((t)=>t.canStream && t.fitsSuggestions).toList() ?? <Track>[];
                    if (songs.isEmpty) {
                      return ListTile(title: Text(snapshot.hasError ? 'Connection error' : 'No matches for $mood'),
                        trailing: TextButton(onPressed: () => choose(mood), child: const Text('Retry')));
                    }
                    return HomeBanner(track: songs.first, label: '$mood mix',
                      onPlay: () {
                        scope.player.playQueue(songs,autoFill:true);
                        PlayerScreen.open(context);
                      });
                  },
                ))
              else
                const SliverToBoxAdapter(child: ResumeBanner()),
              SliverToBoxAdapter(child: _FeedHeading(
                title: 'Recently Played',
                action: TextButton(
                  onPressed: recent.isEmpty ? null : () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const _HistoryScreen())),
                  child: const Text('View all'),
                ),
              )),
              if (recent.isEmpty)
                const SliverToBoxAdapter(child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text('Songs you play will appear here.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                ))
              else
                SliverToBoxAdapter(child: LayoutBuilder(builder: (context, box) {
                  final side = (box.maxWidth * .385).clamp(122.0, 178.0).toDouble();
                  final scale = MediaQuery.textScalerOf(context);
                  return SizedBox(
                    height: side + 28 + 1.6 * (scale.scale(15) + scale.scale(13)),
                    child: ListView.separated(
                      key: const PageStorageKey('recent-horizontal'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: recent.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (_, i) {
                        final track = recent[i];
                        return SizedBox(width: side, child: _RecentCard(
                          track: track, side: side,
                          onTap: () => scope.player.playTrack(track, contextQueue: recent, autoFill: true),
                          onRemove: () => scope.library.removePlay(track),
                        ));
                      },
                    ),
                  );
                })),
              const SliverToBoxAdapter(child: ListeningHome()),
              if (home.isLoading && home.isEmpty)
                const SliverToBoxAdapter(child: Padding(
                  padding: EdgeInsets.only(top: 12), child: HomeLoadingSkeleton()))
              else if (home.errorMessage != null && home.isEmpty)
                SliverFillRemaining(hasScrollBody: false, child: ErrorStateView(
                  title: 'Could not load music feed', message: home.errorMessage!,
                  onRetry: () => home.load(refresh: true)))
              else ...[
                if (home.errorMessage == 'Connection error')
                  SliverToBoxAdapter(child: ErrorStateView(message: home.errorMessage!,
                    onRetry: () => home.load(refresh: true)))
                else if (home.errorMessage != null)
                  SliverToBoxAdapter(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(children: [
                      Expanded(child: Text(home.errorMessage!,
                        style: const TextStyle(color: AppTheme.error))),
                      TextButton(onPressed: () => home.load(refresh: true), child: const Text('Retry')),
                    ]),
                  )),
                if (trending.isNotEmpty) ..._section(context, 'Trending Now', trending),
                if (recommended.isNotEmpty) ..._section(context, 'Recommended', recommended),
                if (home.featuredPlaylists.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: _FeedHeading(title: 'Featured Playlists')),
                  SliverToBoxAdapter(child: SizedBox(height: 214,
                    child: ListView.separated(scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: home.featuredPlaylists.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final collection = home.featuredPlaylists[index];
                        return CollectionCard(collection: collection, onTap: () =>
                          Navigator.push(context, MaterialPageRoute<void>(
                            builder: (_) => CollectionDetailScreen(collection: collection))));
                      },
                    ),
                  )),
                ],
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 18)),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _section(BuildContext context, String title, List<Track> tracks) => [
    SliverToBoxAdapter(child: _FeedHeading(title: title, action: TextButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
        builder: (_) => CollectionDetailScreen(collection: MusicCollection(
          id: 'feed_${title.toLowerCase().replaceAll(' ', '_')}',
          sourceId: 'local_view', title: title, ownerName: 'Khayaal Feed',
          tracks: tracks, trackCount: tracks.length,
        )),
      )),
      child: const Text('See all', style: TextStyle(color: AppTheme.primarySoft, fontSize: 12)),
    ))),
    SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverList.builder(
        itemCount: tracks.length,
        itemBuilder: (context, index) => TrackTile(track: tracks[index], showLikeButton: false,
          indexNumber: title == 'Trending Now' ? index + 1 : null,
          onTap: () => playOrOpenTrack(context, track: tracks[index], contextQueue: tracks)),
      ),
    ),
  ];
}

class _FeedHeading extends StatelessWidget {
  const _FeedHeading({required this.title, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 13, 20, 8),
    child: Row(children: [
      Expanded(child: Text(title, style: AppTheme.editorial)),
      if (action != null) action!,
    ]),
  );
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.track, required this.side, required this.onTap, required this.onRemove});
  final Track track;
  final double side;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      onLongPress: () => showTrackOptionsSheet(context, track: track),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Stack(children: [
          ArtworkImage(imageUrl: track.artworkUrl, width: side, height: side, borderRadius: 14),
          Positioned(top: 0, right: 0, child: PopupMenuButton<String>(
            tooltip: 'Track options',
            icon: const CircleAvatar(radius: 16, backgroundColor: Color(0x99000000),
              child: Icon(Icons.more_horiz, color: Colors.white, size: 20)),
            onSelected: (v) {
              if (v == 'remove') {
                onRemove();
              } else {
                showTrackOptionsSheet(context, track: track);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'options', child: Text('More options')),
              PopupMenuItem(value: 'remove', child: Text('Remove from history')),
            ],
          )),
        ]),
        const SizedBox(height: 9),
        Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: AppTheme.songTitle.copyWith(fontSize: 15, height: 1.3)),
        const SizedBox(height: 3),
        Text(track.artistName, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: AppTheme.songDetails.copyWith(fontSize: 13, height: 1.3)),
      ]),
    ),
  );
}

class _HistoryScreen extends StatelessWidget {
  const _HistoryScreen();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.library,
      builder: (context, _) {
        final tracks = List<Track>.of(scope.library.recent);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Recently Played'),
            actions: [
              if (tracks.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: 'Listening history',
                  onSelected: (_) => scope.library.removePlay(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'clear', child: Text('Clear listening history')),
                  ],
                ),
            ],
          ),
          bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
          body: tracks.isEmpty
              ? const Center(child: Text('Songs you play will appear here.'))
              : ListView.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return TrackTile(
                      track: track,
                      onTap: () {
                        scope.player.playTrack(track, contextQueue: tracks, autoFill: true);
                        if (track.canStream) PlayerScreen.open(context);
                      },
                    );
                  },
                ),
        );
      },
    );
  }
}
