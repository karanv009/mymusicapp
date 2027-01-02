import 'dart:math' as math;
import 'dart:typed_data';

typedef Sample = List<List<double>>;

/// 16 kHz mono. Only the current utterance is buffered. No raw PCM is saved.
class Segmenter {
  double _noise = 100;
  int _quiet = 0;
  bool _overrun = false;
  final _frames = <Int16List>[];
  Int16List? _last;
  Int16List? push(Int16List frame) {
    var power = 0.0;
    for (final x in frame) {
      power += x * x;
    }
    final rms = math.sqrt(power / frame.length);
    final loud = rms > math.max(210, _noise * 2.6);
    if (!loud && _frames.isEmpty) _noise = .95 * _noise + .05 * rms;
    _quiet = loud ? 0 : _quiet + 1;
    if (_overrun) {
      if (_quiet >= 14) _overrun = false;
      return null;
    }
    if (_frames.isEmpty && !loud) {
      _last = frame;
      return null;
    }
    if (_frames.isEmpty && _last != null) _frames.add(_last!);
    _last = null;
    _frames.add(frame);
    if (_frames.length > 135) {
      _frames.clear();
      _overrun = true;
      return null;
    }
    if (_quiet < 14) return null;
    final n = _frames.length - _quiet;
    final data = n >= 19
        ? Int16List.fromList(_frames.take(n + 1).expand((x) => x).toList())
        : null;
    _frames.clear();
    return data;
  }
}

/// Log filter energies and a cepstral transform, followed by time alignment.
class VoicePrint {
  static final _coeff = List.generate(
    20,
    (i) => 2 * math.cos(2 * math.pi * (150 * math.pow(28, i / 19)) / 16000),
  );
  static final _win = List.generate(
    320,
    (i) => .54 - .46 * math.cos(2 * math.pi * i / 319),
  );
  static final _dct = List.generate(
    12,
    (k) =>
        List.generate(20, (i) => math.cos(math.pi * (i + .5) * (k + 1) / 20)),
  );
  static Sample extract(Int16List pcm) {
    final out = <List<double>>[];
    final w = Float64List(320);
    for (int start = 0; start + 320 <= pcm.length; start += 320) {
      for (int i = 0; i < 320; i++) {
        final j = start + i;
        w[i] = (pcm[j] - (j == 0 ? 0 : .96 * pcm[j - 1])) * _win[i];
      }
      final spectrum = _coeff.map((c) {
        double a = 0, b = 0;
        for (final x in w) {
          final y = x + c * a - b;
          b = a;
          a = y;
        }
        return math.log(math.max(1.0, a * a + b * b - c * a * b));
      }).toList();
      final f = _dct.map((row) {
        double sum = 0;
        for (int j = 0; j < 20; j++) {
          sum += row[j] * spectrum[j];
        }
        return sum;
      }).toList();
      out.add(f);
    }
    if (out.isEmpty) return out;
    for (int j = 0; j < 12; j++) {
      final mean = out.fold<double>(0, (s, f) => s + f[j]) / out.length;
      for (final f in out) {
        f[j] -= .75 * mean;
      }
    }
    for (final f in out) {
      final norm = math.sqrt(f.fold<double>(1, (s, x) => s + x * x));
      for (int j = 0; j < 12; j++) {
        f[j] /= norm;
      }
    }
    return out;
  }

  static double distance(Sample a, Sample b) {
    if (a.isEmpty ||
        b.isEmpty ||
        a.length > b.length * 1.65 ||
        b.length > a.length * 1.65)
      return 2;
    var prev = List.filled(b.length + 1, double.infinity)..[0] = 0;
    for (int i = 1; i <= a.length; i++) {
      final next = List.filled(b.length + 1, double.infinity);
      for (int j = 1; j <= b.length; j++) {
        if ((i / a.length - j / b.length).abs() > .27) continue;
        var d = 1.0;
        for (int k = 0; k < 12; k++) {
          d -= a[i - 1][k] * b[j - 1][k];
        }
        next[j] =
            d + math.min(prev[j - 1], .04 + math.min(prev[j], next[j - 1]));
      }
      prev = next;
    }
    return prev.last / math.max(a.length, b.length);
  }

  static bool matches(Sample value, List<Sample> refs) {
    if (refs.length != 3 || value.length < 19) return false;
    final distances = refs.map((r) => distance(value, r)).toList()..sort();
    return distances[1] < .40;
  }
}

class Standby {
  bool _playing = false;
  DateTime? until;
  bool update(bool visible, bool playing, DateTime now) {
    if (_playing && !playing) until = now.add(const Duration(minutes: 2));
    if (playing) until = null;
    _playing = playing;
    return visible || playing || (until?.isAfter(now) ?? false);
  }
}
