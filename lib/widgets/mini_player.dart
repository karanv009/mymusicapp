import '../widgets/listening_controls.dart';
import 'package:flutter/material.dart';
import '../controllers/app_scope.dart';
import '../controllers/player_controller.dart';
import '../core/theme/app_theme.dart';
import '../screens/player_screen.dart';
import '../models/track.dart';
import 'artwork_image.dart';
import 'selected_listenable_builder.dart';

/// Persistent mini-player beneath the current page.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);

    return SelectedListenableBuilder<(Track?, bool, String?, bool, bool, bool)>(
      listenable: Listenable.merge([scope.player, scope.library]),
      select: () {
        final track = scope.player.currentTrack;
        return (track, track != null && scope.library.isLiked(track),
          scope.player.loadingLabel, scope.player.isPlaying,
          scope.player.lastError != null,
          scope.player.currentIndex > 0 ||
              (scope.player.repeatMode == RepeatModeOption.all && scope.player.queue.length > 1));
      },
      builder: (context, value, _) {
        final (track, liked, loading, playing, hasError, canGoBack) = value;
        if (track == null) return const SizedBox.shrink();

        return Dismissible(
          key: ValueKey('mini_${track.uniqueKey}'),
          direction: DismissDirection.horizontal,
          confirmDismiss: (direction) async {
            if (direction == DismissDirection.startToEnd) {
              await (scope.library.demo ? scope.player.skipToPrevious() : scope.player.swipeTrack(false));
            } else {
              await (scope.library.demo ? scope.player.skipToNext() : scope.player.swipeTrack(true));
            }
            return false;
          },
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            decoration: BoxDecoration(
              color: AppTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.divider),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                onTap: () => PlayerScreen.open(context),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                      child: Row(
                        children: [
                          Hero(
                            tag: 'player_artwork',
                            child: ArtworkImage(
                              imageUrl: track.artworkUrl,
                              width: 44,
                              height: 44,
                              borderRadius: 12,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  loading ?? track.artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: hasError
                                        ? AppTheme.error
                                        : AppTheme.textSecondary,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          HeartButton(liked: liked, size: 20, toggle: () => scope.library.toggleLike(track)),
                          IconButton(
                            tooltip: 'Previous song',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.skip_previous_rounded, size: 23),
                            onPressed: !canGoBack ? null : () {
                              final p = scope.player;
                              final index = p.currentIndex;
                              if (index > 0) {
                                p.jumpToQueueIndex(index - 1);
                              } else if (p.repeatMode == RepeatModeOption.all && p.queue.length > 1) {
                                p.jumpToQueueIndex(p.queue.length - 1);
                              }
                            },
                          ),
                          IconButton(
                            onPressed: scope.player.togglePlayPause,
                            style: IconButton.styleFrom(
                              backgroundColor: AppTheme.surface,
                              foregroundColor: AppTheme.textPrimary, elevation: 5,
                              minimumSize: const Size(40, 40),
                            ),
                            icon: Icon(playing
                                ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              size: 23),
                            tooltip: playing ? 'Pause' : 'Play',
                          ),
                          IconButton(
                            onPressed: scope.player.skipToNext,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.skip_next_rounded, size: 22),
                            tooltip: 'Next song',
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
                      child: ClipRRect(borderRadius: BorderRadius.circular(3),
                        child: RepaintBoundary(
                          child: SelectedListenableBuilder<double>(
                            listenable: scope.player,
                            select: () {
                              final duration = scope.player.duration.inMilliseconds;
                              return duration > 0
                                  ? (scope.player.position.inMilliseconds / duration).clamp(0.0, 1.0).toDouble()
                                  : 0.0;
                            },
                            builder: (context, progress, _) => LinearProgressIndicator(
                              value: progress, minHeight: 3,
                              backgroundColor: AppTheme.background,
                              valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accentWarm),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
