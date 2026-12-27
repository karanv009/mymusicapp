import 'package:flutter/material.dart';
import '../controllers/app_scope.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/playback_router.dart';
import '../models/music_collection.dart';
import '../models/track.dart';
import '../widgets/collection_card.dart';
import '../widgets/error_state_view.dart';
import '../widgets/section_header.dart';
import '../widgets/shimmer_placeholder.dart';
import '../widgets/artwork_image.dart';
import '../widgets/track_tile.dart';
import 'collection_detail_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        scope.home,
        scope.library,
        scope.player,
      ]),
      builder: (context, _) {
        final home = scope.home;
        final activeKey = scope.player.currentTrack?.uniqueKey;
        final isPlaying = scope.player.isPlaying;

        return RefreshIndicator(
          color: AppTheme.primarySoft,
          backgroundColor: AppTheme.surfaceElevated,
          onRefresh: () => home.load(refresh: true),
          child: CustomScrollView(
            key: const PageStorageKey('home'),
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              if (scope.library.recent.isNotEmpty) ...[
                SliverToBoxAdapter(child: SectionHeader(
                  title: 'Recently played', actionLabel: 'Clear all',
                  onAction: () => scope.library.removePlay())),
                SliverToBoxAdapter(child: SizedBox(height: 94,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: scope.library.recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final t = scope.library.recent[index];
                      return SizedBox(width: 232, child: Row(children: [
                        Expanded(child: _PopularTrackCard(track: t,
                          isActive: t.uniqueKey == activeKey, isPlaying: isPlaying,
                          onTap: () => scope.player.playTrack(t,
                            contextQueue: scope.library.recent))),
                        IconButton(tooltip: 'Remove from history',
                          onPressed: () => scope.library.removePlay(t),
                          icon: const Icon(Icons.close, size: 18)),
                      ]));
                    },
                  ))),
              ],
              if (home.isLoading && home.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: HomeLoadingSkeleton(),
                  ),
                )
              else if (home.errorMessage != null && home.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ErrorStateView(
                    title: 'Could not load music feed',
                    message: home.errorMessage!,
                    onRetry: () => home.load(refresh: true),
                  ),
                )
              else ...[
                if (home.errorMessage != null)
                  SliverToBoxAdapter(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.error.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            color: AppTheme.error,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              home.errorMessage!,
                              style: const TextStyle(
                                color: AppTheme.textPrimary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => home.load(refresh: true),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (home.popularTracks.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      title: 'Popular Songs',
                      subtitle: home.activeSourceName,
                      actionLabel: 'See all',
                      onAction: () => _openTracksCollection(
                        context,
                        'Popular Songs',
                        home.popularTracks,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 260,
                        mainAxisExtent: 76,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: home.popularTracks.length,
                      itemBuilder: (context, index) {
                        final track = home.popularTracks[index];
                        return _PopularTrackCard(
                          track: track,
                          isActive: track.uniqueKey == activeKey,
                          isPlaying: isPlaying,
                          onTap: () => playOrOpenTrack(
                            context,
                            track: track,
                            contextQueue: home.popularTracks,
                          ),
                        );
                      },
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 22)),
                ],
                if (home.featuredPlaylists.isNotEmpty) ...[
                  const SliverToBoxAdapter(
                    child: SectionHeader(
                      title: 'Featured Playlists',
                      subtitle: 'Curated collections',
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 214,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding:
                            const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: home.featuredPlaylists.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final collection =
                              home.featuredPlaylists[index];
                          return CollectionCard(
                            collection: collection,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => CollectionDetailScreen(
                                  collection: collection,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 22)),
                ],
                if (home.recommendedTracks.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      title: 'Recommended For You',
                      subtitle: scope.library.preferredGenre != null
                          ? 'Based on ${scope.library.preferredGenre}'
                          : 'Picks from ${home.activeSourceName}',
                      actionLabel: 'See all',
                      onAction: () => _openTracksCollection(
                        context,
                        'Recommended For You',
                        home.recommendedTracks,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    sliver: SliverList.builder(
                      itemCount: home.recommendedTracks.length,
                      itemBuilder: (context, index) {
                        final track = home.recommendedTracks[index];
                        return TrackTile(
                          track: track,
                          onTap: () => playOrOpenTrack(
                            context,
                            track: track,
                            contextQueue: home.recommendedTracks,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ],
          ),
        );
      },
    );
  }

  void _openTracksCollection(
    BuildContext context,
    String title,
    List<Track> tracks,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CollectionDetailScreen(
          collection: MusicCollection(
            id: 'feed_${title.toLowerCase().replaceAll(' ', '_')}',
            sourceId: 'local_view',
            title: title,
            ownerName: 'Khayaal Feed',
            tracks: tracks,
            trackCount: tracks.length,
          ),
        ),
      ),
    );
  }
}


/// Compact discovery card. Uses the existing Home feed, not listening history.
class _PopularTrackCard extends StatelessWidget {
  const _PopularTrackCard({
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.onTap,
  });

  final Track track;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? const Color(0xFF482335) : AppTheme.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Stack(
                alignment: Alignment.bottomRight,
                children: [
                  ArtworkImage(
                    imageUrl: track.artworkUrl,
                    width: 52,
                    height: 52,
                    borderRadius: 10,
                  ),
                  if (isActive)
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        color: AppTheme.primarySoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        size: 14,
                        color: AppTheme.background,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isActive ? AppTheme.primarySoft : AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
