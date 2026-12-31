import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keep the original frame timing and key out the dark matte, not black ink.
class KhayaalMascot extends StatefulWidget {
  const KhayaalMascot(this.asset, this.size, {super.key});
  final String asset;
  final double size;

  @override
  State<KhayaalMascot> createState() => _KhayaalMascotState();
}

typedef _Frame = ({ui.Image image, Duration delay});

// Only two fixed bundled assets. Decode once across successive searches.
final _frames = <String, Future<List<_Frame>>>{};

Future<List<_Frame>> _decode(String asset) async {
  final data = await rootBundle.load(asset);
  final codec = await ui.instantiateImageCodec(
    Uint8List.sublistView(data), targetWidth: 288, allowUpscaling: false);
  final result = <_Frame>[];
  try {
    for (int i = 0; i < codec.frameCount; i++) {
      final frame = await codec.getNextFrame();
      final source = frame.image;
      try {
        final bytes = await source.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bytes == null) throw StateError('Missing mascot pixels');
        final pixels = Uint8List.sublistView(bytes);
        final r = pixels[0], g = pixels[1], b = pixels[2];
        if (pixels[3] == 255) {
          for (int j = 0; j < pixels.length; j += 4) {
            final dr = pixels[j] - r, dg = pixels[j+1] - g, db = pixels[j+2] - b;
            final distance = dr*dr + dg*dg + db*db;
            if (distance >= 144) continue;
            final weight = (distance - 36).clamp(0, 108);
            for (int k = j; k < j + 4; k++) {
              pixels[k] = pixels[k] * weight ~/ 108;
            }
          }
        }
        final ready = Completer<ui.Image>();
        ui.decodeImageFromPixels(pixels, source.width, source.height,
            ui.PixelFormat.rgba8888, ready.complete);
        result.add((image: await ready.future, delay: frame.duration));
      } finally {
        source.dispose();
      }
    }
    return result;
  } catch (_) {
    for (final frame in result) {
      frame.image.dispose();
    }
    rethrow;
  } finally {
    codec.dispose();
  }
}

class _KhayaalMascotState extends State<KhayaalMascot> {
  Timer? timer;
  List<_Frame> frames = const [];
  int index = 0;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final asset = widget.asset;
    try {
      final loaded = await _frames.putIfAbsent(asset, () => _decode(asset));
      if (!mounted) return;
      setState(() => frames = loaded);
      _schedule();
    } catch (_) {
      _frames.remove(asset);
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  void _schedule() {
    timer?.cancel();
    if (!TickerMode.of(context) || MediaQuery.disableAnimationsOf(context)
        || frames.length < 2) return;
    final delay = frames[index].delay;
    timer = Timer(delay > Duration.zero ? delay : const Duration(milliseconds: 100), () {
      if (!mounted) return;
      setState(() => index = (index + 1) % frames.length);
      _schedule();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: failed ? Image.asset(widget.asset, excludeFromSemantics: true)
        : RawImage(image: frames.isEmpty ? null : frames[index].image, fit: BoxFit.contain),
  );
}
