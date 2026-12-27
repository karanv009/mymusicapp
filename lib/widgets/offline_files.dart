import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../controllers/app_scope.dart';
import '../models/track.dart';
import 'track_tile.dart';


// Only include independently hosted files approved for offline distribution.
// Keys are Track.uniqueKey (for example, newpipe:<videoId>). No secrets here.
const downloadFiles = <String, String>{};

Uri? downloadUri(Track track, {Map<String, String> catalog = downloadFiles}) {
  final uri = Uri.tryParse(catalog[track.uniqueKey] ?? '');
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
      uri.userInfo.isNotEmpty || uri.hasFragment) return null;
  return uri;
}

class _Job {
  _Job(this.track);
  final Track track;
  double? progress;
  bool cancelled = false;
  HttpClient? client;
}

final _Downloads _downloads = _Downloads();

class _Downloads extends ChangeNotifier {
  final jobs = <String, _Job>{};
  final saved = <String, Track>{};
  final demo = <String, Track>{};
  String? error;
  late final Future<void> ready = Future.microtask(refresh);
  Future<Directory> directory() async {
    final root = await getApplicationSupportDirectory();
    return Directory('${root.path}/velvet_audio').create(recursive: true);
  }

  int revision = 0;
  void notifySaved() => unawaited(refresh());

  Future<void> refresh() async {
    final version = ++revision;
    try {
      final entries = <String, Track>{};
      if (kIsWeb) {
        entries.addAll(demo);
      } else {
        final dir = await directory();
        final files = await dir.list(followLinks: false).where((f) =>
            f is File && !f.path.endsWith('.part') && !f.path.endsWith('.json')).toList();
        files.sort((a, b) => b.path.compareTo(a.path));
        for (final file in files) {
          final name = file.uri.pathSegments.last;
          var key = file.uri.toString();
          var title = name.replaceFirst(RegExp(r'^\d+_'), '').replaceFirst(RegExp(r'\.[^.]+$'), '');
          var artist = 'Saved in Velvet';
          String? artwork;
          final info = File('${file.path}.json');
          if (await info.exists()) {
            try {
              final data = jsonDecode(await info.readAsString()) as Map;
              title = data['title'] as String;
              artist = data['artist'] as String;
              artwork = data['artwork'] as String?;
              key = data['key'] as String;
            } catch (_) {
              // Keep older files playable even without valid metadata.
            }
          }
          entries[key] = Track(id: file.uri.toString(), sourceId: 'offline',
              title: title, artistName: artist, artworkUrl: artwork);
        }
      }
      if (version != revision) return;
      saved..clear()..addAll(entries);
      error = null;
    } catch (_) {
      if (version == revision) error = 'Could not read app storage.';
    }
    notifyListeners();
  }

  void cancel(_Job job) {
    job.cancelled = true;
    job.client?.close(force: true);
    notifyListeners();
  }

  Future<String?> save(Track track) async {
    await ready;
    final key = track.uniqueKey;
    if (jobs.containsKey(key) || saved.containsKey(key)) return null;
    final uri = downloadUri(track);
    if (!kIsWeb && uri == null) return 'This source has no download for this track.';
    final job = _Job(track);
    jobs[key] = job;
    notifyListeners();
    try {
      if (kIsWeb) {
        for (var i = 1; i <= 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 80));
          if (job.cancelled) return null;
          job.progress = i / 10;
          notifyListeners();
        }
        demo[key] = track;
      } else {
        await transfer(job, uri!);
      }
      if (!job.cancelled) await refresh();
      return error;
    } catch (e) {
      if (job.cancelled) return null;
      return e is FormatException ? e.message : 'Download failed. Check connection and storage.';
    } finally {
      jobs.remove(key);
      notifyListeners();
    }
  }

  Future<void> transfer(_Job job, Uri uri) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    job.client = http;
    File? temp;
    File? pendingInfo;
    try {
      final dir = await directory();
      final request = await http.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 25));
      const types = {'audio/mpeg':'mp3','audio/mp3':'mp3','audio/mp4':'m4a',
        'audio/x-m4a':'m4a','audio/ogg':'ogg','audio/wav':'wav',
        'audio/x-wav':'wav','audio/flac':'flac','audio/aac':'aac'};
      final ext = types[response.headers.contentType?.mimeType];
      if (response.statusCode != 200 || ext == null) {
        throw const FormatException('The download server did not provide a supported audio file.');
      }
      final total = response.contentLength;
      const limit = 100000000;
      if (total > limit) throw const FormatException('File exceeds 100 MB.');
      final path = '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_track.$ext';
      final part = File('$path.part');
      temp = part;
      final out = await part.open(mode: FileMode.write);
      var count = 0;
      var percent = -1;
      try {
        await for (final chunk in response.timeout(const Duration(seconds: 25))) {
          if (job.cancelled) return;
          count += chunk.length;
          if (count > limit) throw const FormatException('File exceeds 100 MB.');
          await out.writeFrom(chunk);
          if (total > 0 && count * 100 ~/ total != percent) {
            percent = count * 100 ~/ total;
            job.progress = (count / total).clamp(0.0, 1.0).toDouble();
            notifyListeners();
          }
        }
      } finally {
        await out.close();
      }
      if (job.cancelled) return;
      if (count == 0 || (total >= 0 && total != count)) {
        throw const FormatException('Incomplete audio file. Retry the download.');
      }
      final track = job.track;
      final info = File('$path.json');
      pendingInfo = info;
      await info.writeAsString(jsonEncode({
        'key': track.uniqueKey, 'title': track.title,
        'artist': track.artistName, 'artwork': track.artworkUrl,
      }), flush: true);
      if (job.cancelled) return;
      await part.rename(path);
      temp = null;
      pendingInfo = null;
    } finally {
      http.close(force: true);
      for (final file in [temp, pendingInfo]) {
        try {
          if (file != null && await file.exists()) await file.delete();
        } on FileSystemException {
          // Unfinished files never appear in Downloads.
        }
      }
    }
  }
}

class PlayerDownloadButton extends StatefulWidget {
  const PlayerDownloadButton({super.key, required this.track});
  final Track track;
  @override
  State<PlayerDownloadButton> createState() => _PlayerDownloadButtonState();
}

class _PlayerDownloadButtonState extends State<PlayerDownloadButton> {
  @override
  void initState() {
    super.initState();
    unawaited(_downloads.ready);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _downloads,
    builder: (context, _) {
      final track = widget.track;
      final job = _downloads.jobs[track.uniqueKey];
      final done = track.sourceId == 'offline' || track.sourceId == 'device' ||
          _downloads.saved.containsKey(track.uniqueKey);
      return IconButton(
        tooltip: done ? 'Saved on device' : job != null ? 'Cancel download' : 'Download audio',
        onPressed: done ? null : () async {
          if (job != null) {
            _downloads.cancel(job);
            return;
          }
          final messenger = ScaffoldMessenger.of(context);
          final message = await _downloads.save(track);
          if (message != null && messenger.mounted) {
            messenger..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(message)));
          }
        },
        icon: job == null
            ? Icon(done ? Icons.download_done_rounded : Icons.download_rounded,
                color: AppTheme.primarySoft, size: 28)
            : SizedBox.square(dimension: 24, child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(value: job.progress, strokeWidth: 2),
                const Icon(Icons.close, size: 14),
              ])),
      );
    },
  );
}

class OfflineFiles extends StatefulWidget {
  const OfflineFiles({super.key});
  @override
  State<OfflineFiles> createState() => _OfflineFilesState();
}

class _OfflineFilesState extends State<OfflineFiles> {
  String? message;
  @override
  void initState() {
    super.initState();
    unawaited(_downloads.ready);
  }

  Future<void> remove(Track track) async {
    final scope = AppScope.of(context);
    final yes = await showDialog<bool>(context: context, builder: (ctx) =>
      AlertDialog(title: const Text('Delete offline copy?'), content: Text('${track.title} will also be removed from favourites, playlists and the queue. If this is the current song, the queue will be cleared.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ]));
    if (yes != true || !mounted) return;
    try {
      final player = scope.player;
      if (player.currentTrack?.uniqueKey == track.uniqueKey) {
        await player.clearQueue(keepCurrent: false);
      } else {
        for (var i = player.queue.length - 1; i >= 0; i--) {
          if (player.queue[i].uniqueKey == track.uniqueKey) {
            await player.removeFromQueue(i);
          }
        }
      }
      if (kIsWeb) {
        _downloads.demo.remove(track.uniqueKey);
        _downloads.notifySaved();
        return;
      }
      final file = File.fromUri(Uri.parse(track.id));
      await file.delete();
      _downloads.notifySaved();
      final info = File('${file.path}.json');
      if (await info.exists()) await info.delete();
      await scope.library.removePlay(track);
      if (scope.library.isLiked(track)) await scope.library.toggleLike(track);
      for (final list in scope.library.userPlaylists) {
        if (list.tracks.any((t) => t.uniqueKey == track.uniqueKey)) {
          await scope.library.removeTrackFromPlaylist(list.id, track);
        }
      }

    } catch (_) {
      if (mounted) setState(() => message = 'Could not finish removing the download.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    return ListenableBuilder(listenable: _downloads, builder: (context, _) {
      final files = _downloads.saved.values.toList();
      return Column(children: [
        if (_downloads.error != null) Text(_downloads.error!),
        if (message != null) Text(message!),
        for (final job in _downloads.jobs.values)
          ListTile(title: Text(job.track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: LinearProgressIndicator(value: job.progress),
            trailing: IconButton(tooltip: 'Cancel download',
              onPressed: () => _downloads.cancel(job), icon: const Icon(Icons.close))),
        if (files.isEmpty && _downloads.jobs.isEmpty && _downloads.error == null)
          const ListTile(title: Text('No downloads yet')),
        for (final t in files)
          TrackTile(track: t, showLikeButton: false,
            trailing: IconButton(tooltip: 'Delete offline copy',
              onPressed: () => remove(t), icon: const Icon(Icons.delete_outline)),
            onTap: () => player.playTrack(t, contextQueue: files)),
        if (!kIsWeb) const Divider(),
      ]);
    });
  }
}
