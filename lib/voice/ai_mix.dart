import 'resolver.dart';

import 'dart:convert';

import '../controllers/app_scope.dart';
import '../models/song_identity.dart';
import 'executor.dart';
import 'command.dart';
import '../models/track.dart';
import '../widgets/offline_files.dart';
import 'ai_stub.dart' if (dart.library.io) 'ai_transport.dart';

const workerUrl = String.fromEnvironment('KHAYAAL_AI_URL');
String sessionToken = '';
String _previous = '';
DateTime? _until;
void resetAi() {
  sessionToken = '';
  _previous = '';
  _until = null;
}

Future<bool?> runMix(
  AppScope scope,
  String words,
  bool Function() active,
  Future<bool> Function(String, String) confirm,
  Future<bool> Function(Command) execute,
) async {
  final uri = Uri.tryParse(workerUrl);
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.host.endsWith('.workers.dev') ||
      uri.userInfo.isNotEmpty) {
    throw const VoiceIssue('Set the AI Worker URL in your build.');
  }
  final player = scope.player;
  final track = player.currentTrack;
  final before = jsonEncode(player.queue.map((t) => t.uniqueKey).toList());
  final index = player.currentIndex;
  void check() {
    if (!active() ||
        !identical(track, player.currentTrack) ||
        player.currentIndex != index ||
        before != jsonEncode(player.queue.map((t) => t.uniqueKey).toList())) {
      throw const VoiceIssue('Playback or queue changed. Please try again.');
    }
  }

  if (words.length > 300) throw const VoiceIssue('Use a shorter request.');
  final data = <String, String>{
    'text': words,
    if (_until?.isAfter(DateTime.now()) == true) 'previous': _previous,
    if (track != null)
      'current': '${track.title} by ${track.artistName}'
          .split('')
          .take(150)
          .join(),
  };
  late final Map<String, dynamic> plan;
  try {
    plan = jsonDecode(
      await requestPlan(uri.resolve('/v2/plan'), sessionToken, data),
    ) as Map<String, dynamic>;
  } catch (e) {
    if (e.toString().contains('HTTP 401')) {
      resetAi();
      throw const VoiceIssue('Check your test token.');
    }
    if (e.toString().contains('HTTP 429'))
      throw const VoiceIssue('AI limit reached. Try later or use Local.');
    throw const VoiceIssue('AI unavailable. Use Local or retry.');
  }
  check();
  const invalid = VoiceIssue('Invalid plan. Please rephrase.');
  final a = plan['action'];
  if (a == 'unsupported')
    throw const VoiceIssue('Try a music or playlist request.');
  if (a == 'clarify')
    throw const VoiceIssue('Please specify the song or playlist and action.');
  String field(String key, int max) {
    final v = plan[key];
    if (v is! String ||
        v.length > max ||
        RegExp(
          r'https?:|[\x00-\x1f\u202a-\u202e\u2066-\u2069]',
          caseSensitive: false,
        ).hasMatch(v))
      throw invalid;
    return v.trim();
  }

  final query = field('query', 120),
      name = field('playlist', 60),
      target = field('target', 90);
  final source = plan['source'], count = plan['count'];
  if (count is! int ||
      count < 1 ||
      count > 15 ||
      plan['playAfter'] is! bool ||
      plan['shuffle'] is! bool ||
      plan['unheard'] is! bool)
    throw invalid;
  final after = plan['playAfter'] == true, shuffle = plan['shuffle'] == true;
  final edit = a == 'create' || a == 'extend';
  final manage = a == 'deletePlaylist' || a == 'rename';
  if ((source == 'search') != query.isNotEmpty ||
      (source != 'search' && plan['unheard'] == true) ||
      (edit || manage || source == 'playlist') != name.isNotEmpty ||
      (a == 'rename' || a == 'moveNext' || a == 'remove') !=
          target.isNotEmpty ||
      (after && !edit) ||
      (shuffle && a != 'play' && !after))
    throw invalid;
  const controls = <String, ActionType>{
    'like': ActionType.like,
    'unlike': ActionType.unlike,
    'download': ActionType.download,
    'likeDownload': ActionType.like,
    'pause': ActionType.pause,
    'resume': ActionType.resume,
    'skip': ActionType.next,
    'previous': ActionType.previous,
    'shuffle': ActionType.shuffle,
    'ordered': ActionType.ordered,
    'reshuffle': ActionType.reshuffle,
    'repeat': ActionType.repeat,
    'repeatOff': ActionType.repeatOff,
    'clear': ActionType.clear,
    'moveNext': ActionType.moveNext,
    'remove': ActionType.remove,
  };
  final control = controls[a];
  if (control != null) {
    if (source != 'none') throw invalid;
    if (track == null) throw const VoiceIssue('Play a song first.');
    final label = switch (a) {
      'likeDownload' => 'Like and download',
      'ordered' => 'Turn shuffle off',
      'repeatOff' => 'Turn repeat off',
      'moveNext' => 'Move to play next',
      'remove' => 'Remove from queue',
      'clear' => 'Clear upcoming queue',
      _ => control.name,
    };
    if (['unlike', 'moveNext'].contains(a) &&
        !await confirm(
          '$label?',
          target.isEmpty
              ? 'Current song: ${track.title} · ${track.artistName}'
              : 'Queue target: $target',
        ))
      return null;
    check();
    await execute(Command(control, target: normalize(target)));
    if (a == 'likeDownload') {
      check();
      await execute(const Command(ActionType.download));
    }
    return false;
  }
  final lib = scope.library;
  String key(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final lists = lib.userPlaylists;
  bool exists(String s) => lib.userPlaylists.any((l) => key(l.title) == key(s));
  final matches = lists.where((l) => key(l.title) == key(name)).toList();
  if (a == 'create' && matches.isNotEmpty)
    throw const VoiceIssue(
      'Playlist exists. Say add to it or choose another name.',
    );
  if (name.isNotEmpty && a != 'create' && matches.length != 1)
    throw const VoiceIssue('Specify one existing playlist by its exact name.');
  final list = matches.firstOrNull;
  void recheck() {
    check();
    final now = lib.userPlaylists;
    if (now.length != lists.length ||
        !now.asMap().entries.every((e) => identical(e.value, lists[e.key])))
      throw const VoiceIssue('Playlists changed. Try again.');
  }

  void remember(String title) {
    _previous = jsonEncode({
      'playlist': title,
      'query': query,
      'count': count,
      'source': source,
    });
    _until = DateTime.now().add(const Duration(minutes: 10));
  }

  if (manage) {
    if (source != 'none' || list == null) throw invalid;
    if (a == 'rename' && (exists(target) || target.length > 60))
      throw const VoiceIssue('Choose a different, shorter name.');
    if (a == 'deletePlaylist' && !key(words).contains(key(name)))
      throw const VoiceIssue('Say the exact playlist name to delete it.');
    if (!await confirm(
      a == 'rename'
          ? 'Rename “${list.title}” to “$target”?'
          : 'Delete playlist “${list.title}”?',
      '${list.tracks.length} songs. Downloaded files stay on your device.',
    ))
      return null;
    recheck();
    if (a == 'rename') {
      await lib.renamePlaylist(list.id, target, description: list.description);
      remember(target);
    } else {
      await lib.deletePlaylist(list.id);
      _previous = '';
      _until = null;
    }
    return false;
  }
  if (!edit && !['play', 'append', 'next'].contains(a) ||
      (a == 'next' && count != 1) ||
      (edit && source == 'playlist'))
    throw invalid;
  final enqueue = a == 'append' || a == 'next';
  if (enqueue && track == null) throw const VoiceIssue('Play a song first.');
  if (a == 'play' &&
      source == 'search' &&
      count == 1 &&
      plan['unheard'] != true &&
      !shuffle) {
    final ok = await SongResolver(scope).direct(query, active);
    if (!ok)
      throw const VoiceIssue('No matching song. Try the title and singer.');
    remember('');
    return true;
  }
  if (source == 'downloads') await offlineDownloads.ready;
  final Iterable<Track> found = switch (source) {
    'search' =>
      await scope.sourceRegistry
          .searchTracks(query, limit: 30)
          .timeout(const Duration(seconds: 10)),
    'queue' => player.queue,
    'favourites' => lib.likedTracks,
    'recent' => lib.recent,
    'downloads' => offlineDownloads.saved.values,
    'playlist' => list!.tracks,
    'current' => [if (track != null) track],
    'none' when a == 'create' && !after => <Track>[],
    _ => throw invalid,
  };
  recheck();
  final exclude = <Track>[
    if (enqueue) ...player.queue,
    if (a == 'extend') ...list!.tracks,
    if (plan['unheard'] == true) ...lib.recent,
  ];
  final ids = exclude.map((t) => t.uniqueKey).toSet(),
      titles = exclude.map(songIdentity).toSet();
  final songs = found
      .where(
        (t) =>
            t.canStream &&
            (source != 'search' || t.fitsSuggestions) &&
            ids.add(t.uniqueKey) &&
            titles.add(songIdentity(t)),
      )
      .take(count)
      .toList();
  if (songs.isEmpty && source != 'none')
    throw const VoiceIssue('No new playable songs found.');
  final play = a == 'play' || after;
  final heading = switch (a) {
    'create' => 'Create “$name”',
    'extend' => 'Add to “$name”',
    'append' => 'Add to queue',
    'next' => 'Play next',
    _ => 'Play selection',
  };
  if ((a == 'extend' || songs.length > 1) &&
      !await confirm(
        '$heading?',
        [
          if (query.isNotEmpty) query,
          if (source != 'none') '${songs.length} selected from $source',
          if (play)
            '${shuffle ? "Shuffle and play" : "Play"} ${a == "extend" ? "the updated playlist" : "these songs"} in a new queue with recommendations.',
          if (a == 'next' && player.shuffleEnabled) 'Shuffle will turn off.',
          for (final t in songs) '${t.title} · ${t.artistName}',
        ].join('\n\n'),
      ))
    return null;
  recheck();
  if (a == 'create') await lib.createPlaylist(name: name, initialTracks: songs);
  if (a == 'extend') await lib.addDownloads(list!.id, songs);
  if (edit) remember(name);
  if (play) {
    if (edit) {
      try {
        check();
      } on VoiceIssue {
        throw const VoiceIssue(
          'Playlist saved. Playback changed, so play it manually.',
        );
      }
    }
    await player.playQueue(
      [if (a == 'extend') ...list!.tracks, ...songs],
      shuffle: shuffle,
      autoFill: true,
    );
  } else if (a == 'next') {
    if (player.shuffleEnabled) await player.toggleShuffle();
    check();
    player.playNext(songs.first);
  } else if (a == 'append') {
    for (final t in songs) {
      player.addToQueue(t);
    }
  }
  if (!edit) remember(name);
  return play;
}
