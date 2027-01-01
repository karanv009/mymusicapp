import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/voice/command.dart';
import 'package:music_app/voice/resolver.dart';
import 'package:music_app/models/track.dart';

void main() {
  const song=Track(id:'a',sourceId:'offline',title:'Jhol',artistName:'Maanu');
  const other=Track(id:'b',sourceId:'offline',title:'Husn',artistName:'Anuv Jain');
  test('reject unrelated and destructive speech',(){
    for(final s in ['','APK delete karo','what is 2 plus 2?', 'open WhatsApp','मौसम बताओ']) {
      expect(Command.parse(s),isNull,reason:s);
    }
    expect(Command.parse('isko delete kar do')!.action,ActionType.clarify);
  });
  test('commands across languages',(){
    expect(Command.parse('Could you download this song?')!.action,ActionType.download);
    expect(Command.parse('isko fav mai daalo')!.action,ActionType.like);
    expect(Command.parse('अगला गाना चलाओ')!.action,ActionType.next);
    expect(Command.parse('dobara shuffle karo')!.action,ActionType.reshuffle);
    expect(Command.parse('30 second peeche karo')!.target,'-30');
  });
  test('keep order, deduplicate, reject over ten',(){
    expect(Command.parse('Kesariya aur Jhol aur Kesariya ki playlist banao')!.names,['kesariya','jhol']);
    expect(Command.parse(List.generate(11,(i)=>'track $i').join(', ')),isNull);
    expect(Command.parse('add Jhol to queue')!.action,ActionType.add);
  });
  test('replace or remove a specific track',(){
    final swap=Command.parse('Jhol ki jagah Husn lagao')!;
    expect(swap.target,'jhol');
    expect(swap.names,['husn']);
    expect(Command.parse('Remove Jhol from the queue')!.target,'jhol');
    expect(Command.parse('Jhol ko queue se hata do')!.target,'jhol');
  });
  test('refuse missing or ambiguous targets',(){
    expect(targetIndex('jhol',[other,song,song],0),isNull);
    expect(targetIndex('third',[other,song],0),isNull);
    expect(targetIndex('next',[other,song],0),1);
    expect(targetIndex('isko',[other,song],0),0);
  });
  test('prefer exact title and respect requested artist',(){
    expect(rankSong('jhol',song),100);
    expect(rankSong('jhol by another artist',song),0);
    expect(rankSong('jhol',other),0);
  });
}
