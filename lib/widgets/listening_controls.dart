import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../controllers/player_controller.dart';
import 'artwork_image.dart';

class SwipeCover extends StatefulWidget {
  const SwipeCover({super.key, required this.player, required this.child, required this.size});
  final PlayerController player;
  final Widget child;
  final double size;
  @override
  State<SwipeCover> createState() => _SwipeCoverState();
}

class _SwipeCoverState extends State<SwipeCover> {
  double x = 0;
  bool dragging = false;
  void reset() => setState(() { x = 0; dragging = false; });
  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final next = p.currentIndex + (x < 0 ? 1 : -1);
    final preview = next >= 0 && next < p.queue.length && !(p.shuffleEnabled && x < 0)
        ? p.queue[next] : null;
    final duration = dragging || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero : const Duration(milliseconds: 190);
    return GestureDetector(
      onHorizontalDragStart: (_) => setState(() => dragging = true),
      onHorizontalDragUpdate: (d) => setState(() {
        x = (x + d.delta.dx / widget.size).clamp(-1.0, 1.0).toDouble();
      }),
      onHorizontalDragCancel: reset,
      onHorizontalDragEnd: (d) {
        final forward = x < 0;
        final commit = x.abs() > .5 || (x.abs() > .08 && (d.primaryVelocity ?? 0) * x.sign > 550);
        reset();
        if (commit && (forward ? p.hasNext : p.currentIndex > 0 || p.repeatMode == RepeatModeOption.all)) {
          HapticFeedback.selectionClick();
          p.swipeTrack(forward);
        }
      },
      child: ClipRRect(borderRadius: BorderRadius.circular(20),
        child: Stack(children: [
          AnimatedSlide(offset: Offset(x, 0), duration: duration, child: widget.child),
          if (preview != null && x != 0)
            Positioned.fill(child: FractionalTranslation(
              translation: Offset(x + (x < 0 ? 1 : -1), 0),
              child: ArtworkImage(imageUrl: preview.artworkUrl, width: widget.size,
                  height: widget.size, borderRadius: 19))),
        ])),
    );
  }
}

class HeartButton extends StatelessWidget {
  const HeartButton({super.key, required this.liked, required this.toggle, this.size = 20});
  final bool liked;
  final VoidCallback toggle;
  final double size;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: liked ? 'Remove from favourites' : 'Add to favourites',
    visualDensity: size < 24 ? VisualDensity.compact : VisualDensity.standard,
    icon: AnimatedScale(scale: liked ? 1.08 : 1, duration: const Duration(milliseconds: 160),
      child: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: liked ? const Color(0xffff526b) : Colors.white70, size: size)),
    onPressed: () {
      if (!liked && !MediaQuery.disableAnimationsOf(context)) {
        HapticFeedback.lightImpact();
        final overlay = Overlay.of(context);
        final box = context.findRenderObject()! as RenderBox;
        final center = box.localToGlobal(box.size.center(Offset.zero),
            ancestor: overlay.context.findRenderObject());
        final entry = OverlayEntry(builder: (_) => Positioned(
          left: center.dx - 45, top: center.dy - 88, width: 90, height: 98,
          child: IgnorePointer(child: ExcludeSemantics(child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: 1.0), duration: const Duration(milliseconds: 800),
            builder: (_, t, child) => Stack(children: [
              for (int i = 0; i < 5; i++)
                Positioned(left: 39 + (i - 2) * 16 * t, bottom: 4 + (54 + i % 3 * 11) * t,
                  child: Opacity(opacity: 1 - t, child: Icon(Icons.favorite,
                      size: 9.0 + i % 3 * 2, color: i.isEven ? Colors.pinkAccent : Colors.redAccent))),
            ]),
          )))));
        overlay.insert(entry);
        Timer(const Duration(milliseconds: 820), () { entry.remove(); entry.dispose(); });
      }
      toggle();
    },
  );
}
