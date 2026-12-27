import 'package:flutter/material.dart';
import '../controllers/app_scope.dart';
import '../core/theme/app_theme.dart';
import '../screens/player_screen.dart';
import 'artwork_image.dart';

/// Persistent mini-player anchored above the bottom navigation bar.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);

    return ListenableBuilder(
      listenable: scope.player,
      builder: (context, _) {
        final track = scope.player.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final durationMs = scope.player.duration.inMilliseconds;
        final posMs = scope.player.position.inMilliseconds;
        final progress = durationMs > 0
            ? (posMs / durationMs).clamp(0.0, 1.0)
            : 0.0;

        return Dismissible(
          key: ValueKey('mini_${track.uniqueKey}'),
          direction: DismissDirection.horizontal,
          confirmDismiss: (direction) async {
            if (direction == DismissDirection.startToEnd) {
              await scope.player.skipToPrevious();
            } else {
              await scope.player.skipToNext();
            }
            return false;
          },
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF54263A), Color(0xFF291E28)],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppTheme.primary.withValues(alpha: 0.25),
              ),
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
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                      child: Row(
                        children: [
                          Hero(
                            tag: 'player_artwork',
                            child: ArtworkImage(
                              imageUrl: track.artworkUrl,
                              width: 46,
                              height: 46,
                              borderRadius: 12,
                            ),
                          ),
                          const SizedBox(width: 12),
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
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  scope.player.isLoading
                                      ? 'Buffering…'
                                      : track.artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: scope.player.lastError != null
                                        ? AppTheme.error
                                        : AppTheme.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                            IconButton(
                              onPressed: scope.player.togglePlayPause,
                              style: IconButton.styleFrom(
                                backgroundColor: AppTheme.primarySoft,
                                foregroundColor: AppTheme.background,
                              ),
                              icon: Icon(
                                scope.player.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: AppTheme.background,
                                size: 26,
                              ),
                              tooltip:
                                  scope.player.isPlaying ? 'Pause' : 'Play',
                            ),
                          IconButton(
                            onPressed: scope.player.skipToNext,
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: AppTheme.textSecondary,
                              size: 24,
                            ),
                            tooltip: 'Next track',
                          ),
                        ],
                      ),
                    ),
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppTheme.primarySoft,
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
