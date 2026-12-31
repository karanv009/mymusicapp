part of 'offline_files.dart';

final upNextAudio = UpNextAudioCache();

/// Hidden storage for the next few songs in Up Next. Never listed anywhere.
class UpNextAudioCache {
  static const slots = 3;
  static const budget = 50 * 1000 * 1000;
  static const maxTries = 3;

  late final _store = OfflineDownloadStore(directoryProvider: _directory);
  List<Track> _wanted = const [];
  String? _playing;
  Future<ResolvedAudioUrl> Function(Track track)? _resolve;
  final _tries = <String, int>{};
  final _waiting = <String, Timer>{};
  bool _paused = true;

  void resetRetries() {
    for (final timer in _waiting.values) {
      timer.cancel();
    }
    _waiting.clear();
    _tries.clear();
  }

  void stop() {
    resetRetries();
    _paused = true;
    _changed = false;
    _wanted = const [];
    _playing = null;
    _resolve = null;
    final worker = _active;
    if (worker != null) {
      for (final job in worker.jobs.values.toList()) {
        worker.cancel(job);
      }
    }
  }
  OfflineDownloadStore? _active;
  bool _busy = false;
  bool _changed = false;

  Future<Directory> _directory() async => Directory(
      '${(await getTemporaryDirectory()).path}/khayaal_up_next');

  /// Keeps exactly [next] (at most [slots]) plus the song now playing.
  void sync(List<Track> next, String? playing,
      Future<ResolvedAudioUrl> Function(Track track) resolve, {required bool paused}) {
    if (kIsWeb) return;
    _paused = paused;
    _wanted = next.take(slots).toList();
    _playing = playing;
    _resolve = resolve;
    _changed = true;
    final keys = _wanted.map((t) => t.uniqueKey).toSet();
    // A song that left Up Next gets a clean start if it comes back.
    _tries.removeWhere((key, _) => !keys.contains(key));
    for (final key in _waiting.keys.toList()) {
      if (paused || !keys.contains(key)) _waiting.remove(key)?.cancel();
    }
    final active = _active;
    if (active != null) {
      for (final job in active.jobs.values.toList()) {
        if (paused || !keys.contains(job.track.uniqueKey)) active.cancel(job);
      }
    }
    if (!_busy) unawaited(_run());
  }

  Future<Track?> find(Track track) async {
    if (kIsWeb || track.sourceId == 'offline' || track.sourceId == 'device') {
      return null;
    }
    try {
      return await _store.findCompleteLocalTrack(track);
    } catch (_) {
      return null;
    }
  }

  Future<void> discard(Track track) async {
    final local = await find(track);
    if (local == null) return;
    await _delete(File.fromUri(Uri.parse(local.id)));
    await _store.refresh();
  }

  Future<void> _delete(File audio) async {
    if (await audio.exists()) await audio.delete();
    final info = File('${audio.path}.json');
    if (await info.exists()) await info.delete();
  }

  /// Removes songs that left Up Next, along with unfinished files.
  Future<void> _clean() async {
    await _store.refresh();
    if (_changed || _store.error != null) return;
    final keep = {..._wanted.map((t) => t.uniqueKey), _playing};
    final kept = <String>{
      for (final entry in _store.saved.entries)
        if (keep.contains(entry.key)) File.fromUri(Uri.parse(entry.value.id)).path,
    };
    final folder = await _store.directory();
    await for (final item in folder.list(followLinks: false)) {
      if (item is! File) continue;
      final audio = item.path.endsWith('.json')
          ? item.path.substring(0, item.path.length - 5)
          : item.path;
      if (_changed) return;
      if (!kept.contains(audio) && await item.exists() && !_changed) {
        await item.delete();
      }
    }
    await _store.refresh();
  }

  /// Space left for one more song, within the budget and the phone's storage.
  Future<int> _allowance() async {
    var used = 0;
    final folder = await _store.directory();
    await for (final item in folder.list(followLinks: false)) {
      if (item is File) used += await item.length();
    }
    int free;
    try {
      free = await const MethodChannel('khayaal/storage')
              .invokeMethod<int>('availableBytes') ?? 0;
    } catch (_) {
      // Skip speculative writes if the device cannot report free space.
      return 0;
    }
    return math.min(budget - used, free - RecentAudioCache.reserve);
  }

  void _retryLater(String key) {
    final tries = (_tries[key] ?? 0) + 1;
    _tries[key] = tries;
    if (tries >= maxTries) return;
    _waiting.remove(key)?.cancel();
    _waiting[key] = Timer(Duration(seconds: 5 * tries * tries), () {
      _waiting.remove(key);
      if (_paused || !_wanted.any((t) => t.uniqueKey == key)) return;
      _changed = true;
      if (!_busy) unawaited(_run());
    });
  }

  // One worker downloads one song at a time, so cleaning never races a save.
  Future<void> _run() async {
    _busy = true;
    try {
      while (_changed) {
        _changed = false;
        if (_paused && _wanted.isNotEmpty) continue;
        await _clean();
        if (_paused || _changed || _store.error != null) continue;
        for (final track in _wanted) {
          if (_changed) break;
          final key = track.uniqueKey;
          if (!RecentAudioCache.eligible(track.duration) ||
              _waiting.containsKey(key) ||
              (_tries[key] ?? 0) >= maxTries ||
              _store.saved.containsKey(key)) {
            continue;
          }
          if (await recentAudio.replay(track) != null) continue;
          final allowance = await _allowance();
          if (allowance <= 0) break;
          final worker = OfflineDownloadStore(
              directoryProvider: _directory, maxFileSizeBytes: allowance);
          try {
            await worker.ready;
            // The queue may have changed during the waits above.
            if (_changed || _paused) break;
            _active = worker;
            final failure =
                await worker.save(track, resolveDownload: _resolve);
            if (_changed || _paused) break;
            if (failure != null) {
              debugPrint('Up Next audio not saved: $failure');
              _retryLater(key);
            } else {
              _tries.remove(key);
            }
          } finally {
            _active = null;
            worker.dispose();
          }
          await _store.refresh();
        }
      }
    } catch (e) {
      debugPrint('Up Next storage unavailable: ${e.runtimeType}');
    } finally {
      _busy = false;
      if (_changed) unawaited(_run());
    }
  }
}
