import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:cached_network_image/cached_network_image.dart';
import '../core/theme/app_theme.dart';
import '../services/artwork_cache.dart';

/// Read a tiny sample once per cover. Never recolour the controls or text.
class AlbumBackdrop extends StatefulWidget {
  const AlbumBackdrop({super.key, required this.url, required this.child});
  final String? url;
  final Widget child;
  @override
  State<AlbumBackdrop> createState() => _AlbumBackdropState();
}

class _AlbumBackdropState extends State<AlbumBackdrop> {
  static final _recent = <String, Color>{};
  ImageStream? _stream;
  ImageStreamListener? _listener;
  void _detach() {
    if (_listener != null) _stream?.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  Color? _tint;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(AlbumBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url) _refresh();
  }

  void _refresh() {
    _detach();
    final revision = ++_revision;
    final url = widget.url;
    _tint = _recent[url];
    if (url == null || url.isEmpty || _tint != null) return;
    _sample(url, revision);
  }

  Future<void> _sample(String url, int revision) async {
    try {
      final ui.Codec codec;
      if (url.startsWith('demo:')) {
        final n = int.tryParse(url.substring(5)) ?? 0;
        _accept(url, revision, HSLColor.fromAHSL(1, (n*47.0+282)%360, .52, .26).toColor());
        return;
      }
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
        final provider = CachedNetworkImageProvider(url);
        final stream = provider.resolve(ImageConfiguration.empty);
        late ImageStreamListener listener;
        listener = ImageStreamListener((info, _) {
          _detach();
          _readImage(info.image, url, revision).whenComplete(info.dispose);
        }, onError: (Object e, StackTrace? stack) => _detach());
        _stream = stream;
        _listener = listener;
        stream.addListener(listener);
        return;
      }
      final bytes = await artworkCache.load(url);
      if (!mounted || revision != _revision) return;
      codec = await ui.instantiateImageCodec(bytes, targetWidth: 24, targetHeight: 24);
      try {
        final frame = await codec.getNextFrame();
        try {
          await _readImage(frame.image, url, revision);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      // Missing artwork retains the default palette.
    }
  }

  Future<void> _readImage(ui.Image image, String url, int revision) async {
    if (!mounted || revision != _revision) return;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(image, Rect.fromLTWH(0,0,image.width.toDouble(),image.height.toDouble()),
          const Rect.fromLTWH(0,0,24,24), Paint()..filterQuality=FilterQuality.low);
      final picture = recorder.endRecording();
      final sample = picture.toImageSync(24,24);
      picture.dispose();
      try {
        final data = await sample.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) return;
        final bins = List<double>.filled(24,0);
        for (int i=0; i<data.lengthInBytes; i+=4) {
          if (data.getUint8(i+3)<200) continue;
          final hsl=HSLColor.fromColor(Color.fromARGB(255,data.getUint8(i),
              data.getUint8(i+1),data.getUint8(i+2)));
          if(hsl.lightness<.09 || hsl.lightness>.92 || hsl.saturation<.12) continue;
          bins[(hsl.hue/15).floor()%24] += hsl.saturation;
        }
        final peak=bins.reduce((a,b)=>a>b?a:b);
        if(peak<2) return;
        _accept(url,revision,HSLColor.fromAHSL(1,bins.indexOf(peak)*15.0+7.5,.49,.265).toColor());
      } finally {
        sample.dispose();
      }
    } catch (_) {
      // A browser may prevent reading cross-origin pixels.
    }
  }

  void _accept(String url,int revision,Color color) {
    if(!mounted || revision!=_revision) return;
    if(_recent.length>=32) _recent.remove(_recent.keys.first);
    _recent[url]=color;
    setState(()=>_tint=color);
  }

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds:650),
    curve: Curves.easeInOut,
    decoration: BoxDecoration(gradient:LinearGradient(
      begin:Alignment.topCenter, end:Alignment.bottomCenter,
      colors:[_tint ?? const Color(0xff273449), AppTheme.background, AppTheme.background],
      stops:const [0,.71,1],
    )),
    child:widget.child,
  );
}
