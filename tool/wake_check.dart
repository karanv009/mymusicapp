import 'dart:math';
import 'dart:typed_data';

import '../lib/voice/wake/detector.dart';

void require(bool v) {
  if (!v) throw StateError('Wake regression');
}

void main() {
  final s = Standby(), t = DateTime(2027);
  require(s.update(true, false, t));
  require(!s.update(false, false, t));
  require(s.update(false, true, t));
  require(s.update(false, false, t));
  require(s.update(false, false, t.add(const Duration(seconds: 119))));
  require(!s.update(false, false, t.add(const Duration(seconds: 120))));
  final v = Segmenter();
  for (int i = 0; i < 20; i++) {
    require(v.push(Int16List(320)) == null);
  }
  final r = Random(21);
  final signal = Int16List.fromList(
    List.generate(
      16000,
      (i) => (4000 * sin(2 * pi * (i < 8000 ? 430 : 970) * i / 16000)).round(),
    ),
  );
  for (int i = 0; i < 50; i++) {
    v.push(Int16List.sublistView(signal, i * 320, i * 320 + 320));
  }
  for (int i = 0; i < 13; i++) {
    require(v.push(Int16List(320)) == null);
  }
  final a = VoicePrint.extract(v.push(Int16List(320))!);
  final b = VoicePrint.extract(
    Int16List.fromList(signal.map((x) => x ~/ 2).toList()),
  );
  final noise = VoicePrint.extract(
    Int16List.fromList(List.generate(16000, (_) => r.nextInt(10000) - 5000)),
  );
  require(VoicePrint.matches(b, [a, a, noise]));
  require(!VoicePrint.matches(noise, [a, a, noise]));
  require(!VoicePrint.matches([], [a, a, a]));
  require(!VoicePrint.matches(a, [a]));
  print('PASS standby, silence, segmentation, gain, quorum, noise');
}
