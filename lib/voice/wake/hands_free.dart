import '../resolver.dart';
import '../../screens/player_screen.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../controllers/app_scope.dart';
import '../command.dart';
import '../sheet.dart';
import 'detector.dart';

const _channel = MethodChannel('khayaal/wake');
const _key = 'khayaal.wake.samples1';
bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
final _display = ValueNotifier<_WakeHostState?>(null);

class WakeHost extends StatefulWidget {
  final Widget child;
  const WakeHost({required this.child, super.key});
  @override
  State<WakeHost> createState() => _WakeHostState();
}

class _WakeHostState extends State<WakeHost> with WidgetsBindingObserver {
  final changes = ValueNotifier<int>(0);
  final policy = Standby();
  final refs = <String, List<Sample>>{};
  Segmenter segment = Segmenter();
  late AppScope scope;
  SharedPreferences? prefs;
  Timer? timer, timeout, backup;
  bool enabled = false,
      visible = false,
      running = false,
      listening = false,
      busy = false,
      attached = false;
  bool syncing = false, again = false, blocked = false;
  String? training;
  String message = 'Off';
  int generation = 0;
  DateTime ignoreUntil = DateTime.now();
  bool get ready => refs.values.any((e) => e.length == 3);
  void info(String value) {
    if (mounted) {
      message = value;
      changes.value++;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_android || attached) return;
    attached = true;
    scope = AppScope.of(context);
    visible =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    scope.player.addListener(refresh);
    _channel.setMethodCallHandler(receive);
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final store = await SharedPreferences.getInstance();
      if (!mounted) return;
      prefs = store;
      final raw = jsonDecode(store.getString(_key) ?? '{}') as Map;
      for (final name in ['Hello Khayaal', 'Hey Khayaal']) {
        if (raw[name] == null) continue;
        refs[name] = [
          for (final item in raw[name] as List)
            [
              for (final row in item as List)
                (row as List).cast<num>().map((x) => x.toDouble()).toList(),
            ],
        ];
      }
      enabled = ready && (store.getBool('wakeOn') ?? false);
    } catch (_) {
      refs.clear();
      message = 'Set up your voice again.';
    }
    if (!mounted) return;
    _display.value = this;
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    visible = state == AppLifecycleState.resumed;
    if (visible) blocked = false;
    if (!visible && training != null) cancelTraining();
    refresh();
  }

  bool get wanted {
    final ok = policy.update(visible, scope.player.isPlaying, DateTime.now());
    return (training != null && visible) || (enabled && ready && ok);
  }

  void refresh() {
    if (!mounted || prefs == null) return;
    final need = wanted;
    if (!visible && !scope.player.isPlaying && need && timer == null) {
      final until = policy.until;
      if (until != null)
        timer = Timer(until.difference(DateTime.now()), () {
          timer = null;
          refresh();
        });
    } else if (visible || scope.player.isPlaying || !need) {
      timer?.cancel();
      timer = null;
    }
    if (syncing) {
      again = true;
      return;
    }
    if (need == running || need && (!visible || blocked)) return;
    unawaited(sync(need));
  }

  Future<bool> native(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> sync(bool need) async {
    syncing = true;
    try {
      segment = Segmenter();
      if (need) {
        final accepted = await native('start');
        if (!mounted) {
          await native('stop');
          return;
        }
        running = accepted && !blocked;
        if (!running) {
          blocked = true;
          info(
            'Could not start. Check microphone permission and reopen the app.',
          );
        } else if (training == null)
          info('Listening for your wake phrase');
      } else {
        running = false;
        await restore();
        await native('stop');
      }
    } finally {
      syncing = false;
      if (again) {
        again = false;
        refresh();
      }
    }
  }

  Future<void> toggle(bool value) async {
    if (value && !await native('allow')) {
      info('Allow microphone access in Android Settings.');
      return;
    }
    if (!mounted) return;
    blocked = false;
    enabled = value;
    if (!value) cancelTraining();
    await prefs?.setBool('wakeOn', value);
    info(value ? 'Starting…' : 'Off');
    refresh();
  }

  Future<void> train(String name) async {
    if (scope.player.isPlaying) {
      info('Pause music before teaching a phrase.');
      return;
    }
    if (!await native('allow')) {
      info('Microphone permission required.');
      return;
    }
    if (!mounted) return;
    blocked = false;
    training = name;
    segment = Segmenter();
    ignoreUntil = DateTime.now().add(const Duration(milliseconds: 450));
    info(
      'Say “$name” once, then wait. Take ${(refs[name]?.length ?? 0) + 1} of 3.',
    );
    timeout?.cancel();
    timeout = Timer(const Duration(seconds: 12), () {
      cancelTraining();
      info('No sample. Tap Teach to retry in a quiet room.');
    });
    refresh();
  }

  void cancelTraining() {
    generation++;
    training = null;
    timeout?.cancel();
    segment = Segmenter();
    refresh();
  }

  Future<void> erase() async {
    await toggle(false);
    refs.clear();
    await prefs?.remove(_key);
    info('Voice samples removed.');
  }

  Future<void> receive(MethodCall c) async {
    if (!mounted) return;
    switch (c.method) {
      case 'off':
      case 'failed':
        running = false;
        blocked = true;
        await restore();
        await toggle(false);
        info(
          c.method == 'failed'
              ? 'Microphone unavailable. Check Android permissions.'
              : 'Off',
        );
        return;
      case 'words':
        if (listening) await dispatch((c.arguments as String).trim());
        return;
      case 'pcm':
        if (!running ||
            busy ||
            listening ||
            DateTime.now().isBefore(ignoreUntil))
          return;
        final b = c.arguments as Uint8List;
        final data = ByteData.sublistView(b);
        for (int pos = 0; pos + 640 <= b.length; pos += 640) {
          final frame = Int16List(320);
          for (int i = 0; i < 320; i++) {
            frame[i] = data.getInt16(pos + 2 * i, Endian.little);
          }
          final utterance = segment.push(frame);
          if (utterance != null) {
            await match(utterance);
            break;
          }
        }
    }
  }

  Future<void> match(Int16List data) async {
    busy = true;
    final version = generation;
    try {
      final sample = await compute(VoicePrint.extract, data);
      if (!mounted || version != generation || !running || !wanted) return;
      final name = training;
      if (name != null) {
        timeout?.cancel();
        training = null;
        refresh();
        final samples = refs.putIfAbsent(name, () => []);
        if (samples.isNotEmpty &&
            samples.every((r) => VoicePrint.distance(r, sample) > .46)) {
          info('That sounded different. Teach the same phrase again.');
        } else if (samples.length < 3) {
          samples.add(sample);
          await prefs?.setString(_key, jsonEncode(refs));
          if (!mounted || version != generation) return;
          info(
            samples.length == 3
                ? '$name is ready. Turn on hands-free.'
                : '${samples.length}/3 saved. Tap Teach again.',
          );
        }
        refresh();
      } else if (enabled &&
          refs.values.any((r) => VoicePrint.matches(sample, r))) {
        listening = true;
        info('Listening for a command…');
        backup = Timer(const Duration(seconds: 13), () {
          if (listening) unawaited(dispatch(''));
        });
        await scope.player.wakeDuck(true);
        if (!mounted || !enabled || !listening) return;
        if (!await native('command')) {
          await restore();
          info('On-device speech unavailable. Use the regular mic.');
          if (mounted && visible && enabled) await openVoice(context);
        }
      }
    } catch (_) {
      await restore();
      info('Try again in a quieter place.');
    } finally {
      busy = false;
      segment = Segmenter();
    }
  }

  Future<void> restore() async {
    backup?.cancel();
    if (!listening) return;
    listening = false;
    ignoreUntil = DateTime.now().add(const Duration(milliseconds: 900));
    try {
      await scope.player.wakeDuck(false);
    } catch (_) {}
  }

  Future<void> dispatch(String words) async {
    await restore();
    if (!mounted || !enabled || !running) return;
    final p = scope.player;
    final parsed = Command.parse(words);
    final action = parsed?.action;
    try {
      if (words.isEmpty) {
        info('No command detected. Check your offline speech pack.');
        return;
      }
      if (p.currentTrack != null) {
        switch (action) {
          case ActionType.pause:
            if (p.isPlaying) await p.pauseForVoice();
            return;
          case ActionType.resume:
            if (!p.isPlaying) await p.togglePlayPause();
            return;
          case ActionType.next:
            if (p.hasNext) await p.skipToNext();
            return;
          case ActionType.previous:
            if (p.currentIndex > 0)
              await p.jumpToQueueIndex(p.currentIndex - 1);
            return;
          default:
            break;
        }
      }
      if (visible && mounted) {
        final resolver = SongResolver(scope);
        final correction = resolver.correction(words);
        final single =
            parsed != null &&
            parsed.action == ActionType.play &&
            parsed.names.length == 1;
        final complex = RegExp(
          r'\b(playlist|mix|songs|gaane|gane|shuffle|download|queue|favourites|favorites|add|delete|remove)\b|प्लेलिस्ट|गाने',
          caseSensitive: false,
        ).hasMatch(words);
        if (correction != null || (single && !complex)) {
          final ok = await resolver.direct(
            correction ?? parsed!.names.single,
            () => mounted && enabled && visible && running,
            correction: correction != null,
          );
          if (!mounted || !visible || !enabled) return;
          if (ok) {
            if (ModalRoute.of(context)?.isCurrent == true)
              unawaited(PlayerScreen.open(context));
            return;
          }
          if (correction != null) {
            info('No other matching version.');
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(content: Text('No other matching version.')),
            );
            return;
          }
        }
        if (mounted && visible) await openVoice(context, heard: words);
      } else {
        info('Open Khayaal for that request.');
      }
    } catch (_) {
      info('Could not run that command.');
    } finally {
      if (mounted && enabled && running && wanted) {
        if (message == 'Listening for a command…')
          info('Listening for your wake phrase');
        await native('rearm');
      }
    }
  }

  @override
  void dispose() {
    if (attached) {
      WidgetsBinding.instance.removeObserver(this);
      scope.player.removeListener(refresh);
      _channel.setMethodCallHandler(null);
      if (_display.value == this) _display.value = null;
      timer?.cancel();
      timeout?.cancel();
      backup?.cancel();
      unawaited(restore());
      unawaited(native('stop'));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class WakeSettings extends StatelessWidget {
  const WakeSettings({super.key});
  @override
  Widget build(BuildContext context) {
    if (!_android) return const SizedBox.shrink();
    return ValueListenableBuilder<_WakeHostState?>(
      valueListenable: _display,
      builder: (context, h, _) {
        if (h == null) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: h.changes,
          builder: (context, _) => ExpansionTile(
            leading: const Icon(Icons.record_voice_over_outlined),
            title: const Text('Hands-free • Beta'),
            subtitle: Text(h.message),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            children: [
              const Text(
                'Teach one phrase 3 times in a quiet room. Each tap records one example. Only voice features are stored on this phone.',
              ),
              for (final name in ['Hello Khayaal', 'Hey Khayaal'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(name),
                  trailing: TextButton(
                    onPressed:
                        h.training != null ||
                            h.listening ||
                            (h.refs[name]?.length ?? 0) >= 3
                        ? null
                        : () => h.train(name),
                    child: Text('Teach ${h.refs[name]?.length ?? 0}/3'),
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Listen for wake phrases'),
                subtitle: const Text(
                  'Uses your mic while open, during playback and up to 2 minutes after pausing in the background. Say the phrase, wait for the beep, then speak.',
                ),
                value: h.enabled,
                onChanged: h.ready && h.training == null ? h.toggle : null,
              ),
              TextButton(
                onPressed: h.erase,
                child: const Text('Turn off & erase voice samples'),
              ),
            ],
          ),
        );
      },
    );
  }
}
