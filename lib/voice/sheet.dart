import 'dart:async';
import 'package:flutter/material.dart';
import '../controllers/app_scope.dart';
import '../services/voice_search.dart'
    if (dart.library.js_interop) '../services/voice_search_web.dart';
import '../screens/player_screen.dart';
import 'command.dart';
import 'executor.dart';

bool _open=false;
Future<void> openVoice(BuildContext context) async {
  if(_open) return;
  _open=true;
  try {
    final scope=AppScope.of(context);
    final showPlayer=await showModalBottomSheet<bool>(
      context:context, isScrollControlled:true, useSafeArea:true,
      showDragHandle:true, builder:(_)=>VoiceSheet(scope));
    if(showPlayer==true && context.mounted) PlayerScreen.open(context);
  } finally { _open=false; }
}

class VoiceSheet extends StatefulWidget {
  final AppScope scope;
  const VoiceSheet(this.scope,{super.key});
  @override
  State<VoiceSheet> createState()=>_VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> {
  String status='Listening…';
  final field=TextEditingController();
  bool busy=false;
  bool closed=false;
  bool listening=false;
  bool get active=>mounted && !closed && ModalRoute.of(context)?.isActive==true;

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_){ if(mounted) submit(); });
  }

  @override
  void dispose(){
    closed=true;
    if(listening) cancelVoice();
    field.dispose();
    super.dispose();
  }

  Future<bool> confirm(String title,String message) async {
    if(!active) return false;
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:SingleChildScrollView(child:Text(message)),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm')),
      ])) ?? false;
  }

  Future<void> submit([String? input]) async {
    if(busy || !active) return;
    final p=widget.scope.player;
    final original=p.currentTrack;
    setState((){busy=true; status=input==null?'Listening…':'Checking command…';});
    try {
      String words='';
      if(input==null) {
        final paused=await p.pauseForVoice();
        try {
          if(!active) return;
          listening=true;
          words=(await listenOnce().timeout(const Duration(seconds:45)))?.trim()??'';
        } finally {
          listening=false;
          if(paused && original!=null &&
              (!active || Command.parse(words)?.action!=ActionType.pause)) {
            await p.resumeForVoice(original);
          }
        }
      } else {
        words=input.trim();
      }
      if(!active) return;
      if(!identical(original,p.currentTrack)) throw const VoiceIssue('Song changed. Try again.');
      field.text=words;
      if(words.isEmpty) throw const VoiceIssue('No speech detected. Try again.');
      final c=Command.parse(words);
      if(c==null) throw const VoiceIssue('Try a music command or a song title.');
      setState(()=>status=c.names.isEmpty?'Checking command…':'Finding your songs…');
      final show=await VoiceExecutor(widget.scope,context,()=>active,confirm).run(c);
      if(active && ModalRoute.of(context)?.isCurrent==true) Navigator.pop(context,show);
    } on VoiceIssue catch(e) {
      status=e.message;
    } on TimeoutException {
      status='Timed out. Try again.';
    } catch (_) {
      status='Could not complete that request. Try typing it.';
    } finally {
      if(active) setState(()=>busy=false);
    }
  }

  @override
  Widget build(BuildContext context)=>SafeArea(child:SingleChildScrollView(
    padding:EdgeInsets.fromLTRB(22,4,22,24+MediaQuery.viewInsetsOf(context).bottom),
    child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text('Khayaal Voice',style:Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height:14),
      if(busy) const LinearProgressIndicator(),
      const SizedBox(height:12),
      Text(status,textAlign:TextAlign.center),
      const SizedBox(height:14),
      TextField(controller:field,enabled:!busy,onSubmitted:submit,
        decoration:const InputDecoration(hintText:'Play Kesariya aur Jhol',border:OutlineInputBorder())),
      const SizedBox(height:12),
      Wrap(spacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[
        TextButton(onPressed:(){closed=true;Navigator.pop(context);},child:const Text('Cancel')),
        IconButton.filled(tooltip:'Speak again',onPressed:busy?null:()=>submit(),icon:const Icon(Icons.mic)),
        FilledButton.tonal(onPressed:busy?null:()=>submit(field.text),child:const Text('Run')),
      ]),
    ])));
}
