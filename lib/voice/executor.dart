import 'dart:async';
import 'package:flutter/material.dart';
import '../controllers/app_scope.dart';
import '../controllers/player_controller.dart';
import '../models/track.dart';
import '../widgets/offline_files.dart';
import '../widgets/playlist_picker_sheet.dart';
import 'command.dart';
import 'resolver.dart';

class VoiceIssue implements Exception {
  final String message;
  const VoiceIssue(this.message);
}

class VoiceExecutor {
  final AppScope scope;
  final BuildContext context;
  final bool Function() active;
  final Future<bool> Function(String, String) confirm;
  VoiceExecutor(this.scope,this.context,this.active,this.confirm);

  Future<bool> run(Command c) async {
    final p=scope.player;
    final lib=scope.library;
    final current=p.currentTrack;
    Track selected() => current ?? (throw const VoiceIssue('Play a song first.'));
    final original=p.queue;
    final index=p.currentIndex;
    void check() {
      if(!active() || !identical(p.currentTrack,current) || p.currentIndex!=index) {
        throw const VoiceIssue('Playback changed. Please try again.');
      }
    }
    void checkQueue() {
      check();
      if(!identical(p.queue,original)) throw const VoiceIssue('Queue changed. Try again.');
    }
    int target() {
      final i=targetIndex(c.target,original,index);
      if(i==null) throw const VoiceIssue('Which song? Use its title or position.');
      return i;
    }
    final a=c.action;
    if(a==ActionType.play && c.names.length==1){
      final ok=await SongResolver(scope).direct(c.names.single,active);
      if(!ok) throw const VoiceIssue('No matching song. Try the title and singer.');
      return true;
    }
    if(current==null && a!=ActionType.play && a!=ActionType.add) {
      throw const VoiceIssue('Play a song first.');
    }
    switch(a) {
      case ActionType.play:
      case ActionType.add:
      case ActionType.insertNext:
      case ActionType.replace:
        final slot=a==ActionType.replace ? target() : null;
        if(slot!=null && ['vo','vo wala','that','that one','वो'].contains(c.names.first)) {
          throw const VoiceIssue('Which replacement song? Say its title.');
        }
        final tracks=await SongResolver(scope).resolve(c.names,active);
        check();
        final seen=<String>{};
        final songs=tracks.whereType<Track>().where((t)=>seen.add(t.uniqueKey)).toList();
        if(songs.isEmpty) throw const VoiceIssue('No matching songs. Try a title and artist.');
        final missing=[for(var i=0;i<tracks.length;i++) if(tracks[i]==null) c.names[i]];
        final title=slot!=null ? 'Replace ${original[slot].title}?' :
            a==ActionType.add ? 'Add to queue?' : a==ActionType.insertNext ? 'Play next?' :
            'Play these songs and continue with recommendations?';
        if((slot!=null || missing.isNotEmpty || songs.length>1) && !await confirm(title,[
          for(final t in songs) '${t.title} · ${t.artistName}',
          if(missing.isNotEmpty) 'Not found: ${missing.join(", ")}',
        ].join('\n\n'))) return false;
        check();
        if(slot!=null) {
          checkQueue();
          await p.replaceVoiceTrack(slot,songs.first);
          return slot==index;
        }
        if(a==ActionType.play || current==null) {
          await p.playQueue(songs,autoFill:true);
          return true;
        }
        if(a==ActionType.insertNext) {
          if(p.shuffleEnabled) await p.toggleShuffle();
          check();
          p.playNext(songs.first);
        } else {
          for(final t in songs) {
            if(!p.queue.any((q)=>q.uniqueKey==t.uniqueKey)) p.addToQueue(t);
          }
        }
      case ActionType.seek:
        await p.seek(p.position+Duration(seconds:int.parse(c.target)));
      case ActionType.next:
        if(!p.hasNext) throw const VoiceIssue('No next song.');
        await p.skipToNext();
      case ActionType.previous:
        if(index<=0) throw const VoiceIssue('No previous song.');
        await p.jumpToQueueIndex(index-1);
      case ActionType.pause:
        await p.pauseForVoice();
      case ActionType.resume:
        if(!p.isPlaying) await p.togglePlayPause();
      case ActionType.like:
      case ActionType.unlike:
        if(lib.isLiked(selected())!=(a==ActionType.like)) await lib.toggleLike(selected());
      case ActionType.download:
        if(selected().sourceId=='device' || selected().sourceId=='offline') {
          throw const VoiceIssue('Already on this device.');
        }
        final messenger=ScaffoldMessenger.of(context);
        unawaited(offlineDownloads.save(selected(),sourceRegistry:scope.sourceRegistry)
          .then<void>((error){
            if(error!=null && messenger.mounted) messenger.showSnackBar(SnackBar(content:Text(error)));
          }).catchError((Object e){
            if(messenger.mounted) messenger.showSnackBar(const SnackBar(content:Text('Download failed.')));
          }));
      case ActionType.deleteCopy:
        await offlineDownloads.ready;
        check();
        final files=offlineDownloads.saved;
        final local=files[selected().uniqueKey] ?? files.values.where((t)=>t.uniqueKey==selected().uniqueKey).firstOrNull;
        if(local==null || local.sourceId!='offline' || selected().sourceId=='device') {
          throw const VoiceIssue('No Khayaal download for this song.');
        }
        if(!context.mounted) return false;
        await confirmKhayaalRemoval(context,local,fromVoice:true);
      case ActionType.clarify:
        throw const VoiceIssue('Say “remove this from queue”, “unlike”, or “delete this download”.');
      case ActionType.playlist:
        if(c.target.isEmpty) {
          await showPlaylistPickerSheet(context,selected());
        } else {
          final lists=lib.userPlaylists.where((l)=>normalize(l.title)==c.target).toList();
          if(lists.length!=1) {
            await showPlaylistPickerSheet(context,selected());
          } else {
            await lib.addTrackToPlaylist(lists.single.id,selected());
          }
        }
      case ActionType.saveQueue:
        final id=await showCreatePlaylistDialog(context);
        if(id!=null) {
          for(final t in original) { await lib.addTrackToPlaylist(id,t); }
        }
      case ActionType.shuffle:
      case ActionType.ordered:
        if(p.shuffleEnabled!=(a==ActionType.shuffle)) await p.toggleShuffle();
      case ActionType.reshuffle:
        await p.reshuffleUpcoming();
      case ActionType.repeat:
      case ActionType.repeatOff:
        final mode=a==ActionType.repeat ? RepeatModeOption.one : RepeatModeOption.off;
        for(var i=0;i<2 && p.repeatMode!=mode;i++) { await p.cycleRepeatMode(); }
      case ActionType.clear:
        if(await confirm('Clear queue?', 'Keep the current song and stop automatic recommendations.')) {
          checkQueue();
          await p.clearQueue();
        }
      case ActionType.remove:
        final i=target();
        if(await confirm('Remove from queue?',original[i].title)) {
          checkQueue();
          await p.removeFromQueue(i);
        }
      case ActionType.moveNext:
        final i=target();
        if(i<=index) throw const VoiceIssue('Choose an upcoming song.');
        if(p.shuffleEnabled) await p.toggleShuffle();
        checkQueue();
        p.reorderQueue(i,index+1);
    }
    return false;
  }
}
