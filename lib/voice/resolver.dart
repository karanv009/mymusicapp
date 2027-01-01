import '../controllers/app_scope.dart';
import '../models/track.dart';
import '../widgets/offline_files.dart';
import 'command.dart';

int rankSong(String query, Track t) {
  if (!t.canStream) return 0;
  final title = normalize(t.title);
  final artist = normalize(t.artistName);
  final parts = normalize(query).split(' by ');
  final key = parts.first;
  if (key.isEmpty || (parts.length > 1 && !'$artist $title'.contains(parts.last))) return 0;
  if (title == key) return 100;
  final tokens = title.split(RegExp(r'[^a-z0-9\u0900-\u097f]+')).toSet();
  if (!key.split(' ').every(tokens.contains)) return 0;
  final variant = ['remix','cover','slowed','reverb','karaoke','mashup']
      .any((v)=>tokens.contains(v) && !key.contains(v));
  return (title.startsWith(key) ? 85 : 65) - (variant ? 40 : 0);
}

int? targetIndex(String name,List<Track> queue,int current) {
  if (current < 0 || current >= queue.length) return null;
  if (['this','current','this song','current song','isko','इसे'].contains(name)) return current;
  const positions = {'next':1,'the next song':1,'next song':1,'agla gaana':1,
    'agla gana':1,'अगला गाना':1,'first':1,'second':2,'second song':2,
    'third':3,'third song':3,'teesra wala':3};
  final pos = positions[name] ?? int.tryParse(name);
  if (pos != null) return pos > 0 && current+pos < queue.length ? current+pos : null;
  final matches = [for(var i=current+1;i<queue.length;i++)
    if(rankSong(name,queue[i])>=65) i];
  return matches.length == 1 ? matches.single : null;
}

class SongResolver {
  final AppScope scope;
  SongResolver(this.scope);
  Future<Track?> find(String name) async {
    Track? best;
    int score = 0;
    void consider(Iterable<Track> tracks) {
      for(final t in tracks) {
        final rank = rankSong(name,t);
        if(rank>score) { best=t; score=rank; }
      }
    }
    consider(offlineDownloads.saved.values);
    if(score==100) return best;
    consider(scope.library.recent);
    consider(scope.library.likedTracks);
    if(score==100) return best;
    try {
      consider(await scope.sourceRegistry.searchTracks(name,limit:8)
          .timeout(const Duration(seconds:8)));
    } catch (_) {
      if(best==null) rethrow;
    }
    return best;
  }

  Future<List<Track?>> resolve(List<String> names,bool Function() active) async {
    await offlineDownloads.ready;
    final results=List<Track?>.filled(names.length,null);
    var index=0;
    Future<void> worker() async {
      while(active() && index<names.length) {
        final i=index++;
        results[i]=await find(names[i]);
      }
    }
    await Future.wait([worker(),worker()]);
    return results;
  }
}
