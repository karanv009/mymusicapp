import '../services/listening.dart';
import '../widgets/offline_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../controllers/app_scope.dart';
import '../core/theme/app_theme.dart';
import '../models/track.dart';
import '../widgets/track_tile.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});
  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen>
    with AutomaticKeepAliveClientMixin {
  static const channel = MethodChannel('velvet/local_audio');
  List<Track> tracks = [];
  bool searching = false;
  String query = '';
  final input = TextEditingController();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }
  bool expanded = false;
  bool busy = false;
  bool demo = false;
  String? error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load({bool pick = false}) async {
    if (busy) return;
    final scope = AppScope.of(context);
    setState(() {
      busy = true;
      error = null;
      demo = scope.sourceRegistry.selectedSourceId == 'preview';
    });
    try {
      if (demo) {
        tracks = [];
      } else {
        final files = await channel.invokeListMethod<dynamic>(pick ? 'pick' : 'list');
        tracks = [
          for (final row in files ?? const [])
            Track(id: row['uri'] as String, sourceId: 'device',
              title: row['name'] as String, artistName: 'On this device'),
        ];
        if (pick && tracks.isNotEmpty) expanded = true;
      }
    } catch (_) {
      error = 'Could not open local audio. Try selecting the files again on Android.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final player = AppScope.of(context).player;
    const accent = Color(0xff9bc3f4);
    final device = tracks.where((t) => matchesTrack(t, query)).toList();
    return CustomScrollView(
      key: const PageStorageKey('downloads'),
      slivers: [
        SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: ListenableBuilder(
            listenable: offlineDownloads,
            builder: (context, _) {
              final queue = [...offlineDownloads.saved.values, ...device]
                  .where((track) => track.canStream && matchesTrack(track, query)).toList();
              final count = offlineDownloads.saved.length;
              return Row(children: [
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(fit: BoxFit.scaleDown, child: Text('Downloads', style: Theme.of(context).textTheme.headlineMedium)),
                    const SizedBox(height: 3),
                    Text(count == 1 ? '1 song' : '$count songs', style: AppTheme.songDetails),
                  ],
                )),
                IconButton(tooltip: searching ? 'Close search' : 'Search downloads',
                  icon: Icon(searching ? Icons.close : Icons.search),
                  onPressed: () => setState(() {
                    searching = !searching;
                    input.clear();
                    query = '';
                  })),
                if (queue.isNotEmpty) ...[
                  IconButton(
                    tooltip: 'Shuffle',
                    color: accent,
                    icon: const Icon(Icons.shuffle_rounded),
                    onPressed: () => player.playQueue(queue, shuffle: true, autoFill: query.isEmpty ? null : false),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    tooltip: 'Play All',
                    style: IconButton.styleFrom(backgroundColor: const Color(0xff476d9c),
                        foregroundColor: Colors.white, shape: const CircleBorder()),
                    onPressed: () => player.playQueue(queue, autoFill: query.isEmpty ? null : false),
                    icon: const Icon(Icons.play_arrow_rounded, size: 28),
                  ),
                ],
              ]);
            },
          ),
        )),
        if (searching) SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(controller: input, autofocus: true,
            onChanged: (v) => setState(() => query = v.trim()),
            decoration: const InputDecoration(hintText: 'Search downloads or device audio',
              prefixIcon: Icon(Icons.search))))),
        if (query.isNotEmpty && device.isEmpty)
          SliverToBoxAdapter(child: ListenableBuilder(listenable: offlineDownloads,
            builder: (_, child) => offlineDownloads.saved.values.any((t) => matchesTrack(t, query))
              ? const SizedBox.shrink() : const ListTile(title: Text('No matching songs')))),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: OfflineFilesSliver(key: ValueKey(query), query: query),
        ),
        if (!demo) ...[
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(children: [
              Material(
                color: const Color(0xff222328),
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Row(children: [
                  Expanded(child: InkWell(
                    onTap: tracks.isEmpty || query.isNotEmpty ? null : () => setState(() => expanded = !expanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 15),
                      child: Row(children: [
                        const Icon(Icons.phone_android_rounded, size: 19),
                        const SizedBox(width: 8),
                        const Flexible(child: Text('On this device',
                            style: TextStyle(fontWeight: FontWeight.w600))),
                        const SizedBox(width: 6),
                        Text('${device.length}', style: AppTheme.songDetails),
                        if (tracks.isNotEmpty && query.isEmpty)
                          Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 18),
                      ]),
                    ),
                  )),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: accent,
                        padding: const EdgeInsets.symmetric(horizontal: 6)),
                    onPressed: busy ? null : () => load(pick: true),
                    child: const Text('+ Import'),
                  ),
                  IconButton(
                    tooltip: 'Refresh device audio',
                    onPressed: busy ? null : () => load(),
                    icon: const Icon(Icons.refresh_rounded, size: 21),
                  ),
                ]),
              ),
              if (busy) const LinearProgressIndicator(),
              if (error != null) ListTile(title: Text(error!)),
            ]),
          )),
          if (expanded || query.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: device.length,
                itemBuilder: (context, index) {
                  final track = device[index];
                  return TrackTile(key: ValueKey('${track.uniqueKey}_$index'), track: track,
                    showLikeButton: false,
                    onTap: () => player.playTrack(track, contextQueue: device, autoFill: false));
                },
              ),
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 18)),
      ],
    );
  }
}
