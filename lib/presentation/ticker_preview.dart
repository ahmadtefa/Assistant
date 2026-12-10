import 'package:flutter/material.dart';

import 'playlist.dart';

/// Where the words sit inside the strip while it moves, in pixels from the
/// strip's left edge.
///
/// Right to left starts just outside the right edge and ends just outside the
/// left one; the other way round is the same journey backwards.
double tickerOffset({
  required bool rightToLeft,
  required double stripWidth,
  required double textWidth,
  required double phase,
}) {
  final double start = rightToLeft ? stripWidth : -textWidth;
  final double end = rightToLeft ? -textWidth : stripWidth;
  return start + (end - start) * phase;
}

/// How far along its journey the strip is, from 0 to 1, after a number of
/// seconds at a speed measured in pixels per second.
///
/// [start] is where the journey begins. The strip's own preview starts at the
/// moment the words are wholly inside it, so the first letter is complete
/// from the first frame instead of arriving from outside the edge; a strip
/// that starts at 0 would show its middle first, which is what makes a long
/// line look like it begins halfway through.
double tickerPhase({
  required double elapsedSeconds,
  required double speed,
  required double distance,
  double start = 0,
}) {
  if (distance <= 0) return 0;
  final double travelled = elapsedSeconds * speed;
  return (start + travelled / distance) % 1.0;
}

/// The screen as it will look: a sample picture with the strip on it, the
/// words moving the way they will move and as fast as they will move.
///
/// The strip can be dragged anywhere on the picture. The place is kept as a
/// fraction of the screen, so the same drag lands in the same spot on the
/// reception screen whatever its size.
class TickerPreview extends StatefulWidget {
  const TickerPreview({
    super.key,
    required this.ticker,
    this.onMoved,
    this.onMovedEnd,
    this.height = 190,
  });

  final Ticker ticker;

  /// Called while the strip is dragged, with the place as a fraction.
  final void Function(double x, double y)? onMoved;

  /// Called when the drag ends, so the place is saved once and not every
  /// frame.
  final VoidCallback? onMovedEnd;

  final double height;

  @override
  State<TickerPreview> createState() => _TickerPreviewState();
}

class _TickerPreviewState extends State<TickerPreview>
    with SingleTickerProviderStateMixin {
  // One long cycle drives the movement: the distance and the speed are worked
  // out from the picture every frame, so changing either takes effect at once
  // instead of starting the words over.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(minutes: 60),
  )..repeat();

  @override
  void initState() {
    super.initState();
    // The clock ticks every frame, and the words have to be drawn again on
    // each tick. Without this the strip is drawn once, at the moment it starts
    // just outside its own edge, and stays empty for as long as it is open.
    _clock.addListener(_tick);
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  /// New words start their journey from the beginning.
  ///
  /// The clock keeps running while somebody types, so without this the new
  /// line appears at whatever point of the journey the old one had reached:
  /// a long line would show its middle and never its first word.
  @override
  void didUpdateWidget(TickerPreview old) {
    super.didUpdateWidget(old);
    if (old.ticker.text != widget.ticker.text) {
      _clock
        ..stop()
        ..value = 0
        ..repeat();
    }
  }

  @override
  void dispose() {
    _clock.removeListener(_tick);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Ticker t = widget.ticker;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints c) {
            final double w = c.maxWidth;
            final double h = c.maxHeight;
            final double stripH = (t.fontSize * 1.9).clamp(28.0, h * 0.45);
            final double stripW = (w * t.width).clamp(60.0, w);
            final TextStyle style = TextStyle(
              fontFamily: t.fontFamily,
              fontSize: t.fontSize.toDouble(),
              fontWeight: t.bold ? FontWeight.w700 : FontWeight.w600,
              color: Color(t.textColor),
              height: 1.2,
            );
            final bool placeholder = t.text.trim().isEmpty;
            // A pipe or a line break is a separator between what the strip
            // says, and the screen shows the parts one after another. The
            // preview shows them all in the one line it draws, so nothing
            // the person typed is missing from the picture.
            final String words = placeholder
                ? 'نص الشريط'
                : tickerSegments(t.text).join('  •  ');
            final TextPainter painter = TextPainter(
              text: TextSpan(text: words, style: style),
              textDirection: TextDirection.rtl,
              maxLines: 1,
            )..layout();
            final double textW = painter.width;
            final double distance = stripW + textW;
            final double seconds = _clock.value * _clock.duration!.inSeconds;
            // The journey starts with the words wholly inside the strip, so
            // the first letter is complete on the first frame. From there the
            // strip scrolls the way it always has.
            final double startPhase = distance <= 0 || textW <= 0
                ? 0
                : (textW / distance).clamp(0.0, 0.999);
            final double phase = tickerPhase(
              elapsedSeconds: seconds,
              speed: t.speed.toDouble(),
              distance: distance,
              start: startPhase,
            );
            final double offset = tickerOffset(
              rightToLeft: t.isRightToLeft,
              stripWidth: stripW,
              textWidth: textW,
              phase: phase,
            );

            // The strip stays inside the picture whatever it is dragged to.
            final double halfW = stripW / 2 / w;
            final double halfH = stripH / 2 / h;
            final double left = (t.x.clamp(halfW, 1 - halfW) * w) - stripW / 2;
            final double top = (t.y.clamp(halfH, 1 - halfH) * h) - stripH / 2;

            return Stack(
              children: <Widget>[
                Positioned.fill(
                  child: _SamplePicture(covered: !t.noBackground),
                ),
                if (!t.noBackground)
                  Positioned(
                    left: left,
                    top: top,
                    width: stripW,
                    height: stripH,
                    child: _StripSurface(
                      color: Color(t.background),
                      child: placeholder
                          ? Center(
                              child: Opacity(
                                opacity: 0.5,
                                child: Text('نص الشريط', style: style),
                              ),
                            )
                          : _words(offset, textW, style, words),
                    ),
                  )
                else
                  Positioned(
                    left: left,
                    top: top,
                    width: stripW,
                    height: stripH,
                    child: placeholder
                        ? Center(
                            child: Opacity(
                              opacity: 0.5,
                              child: Text('نص الشريط', style: style),
                            ),
                          )
                        : _words(offset, textW, style, words),
                  ),
                Positioned(
                  left: left,
                  top: top,
                  width: stripW,
                  height: stripH,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanEnd: (DragEndDetails _) => widget.onMovedEnd?.call(),
                    onPanUpdate: (DragUpdateDetails d) {
                      final double nx = (t.x + d.delta.dx / w).clamp(0.0, 1.0);
                      final double ny = (t.y + d.delta.dy / h).clamp(0.0, 1.0);
                      widget.onMoved?.call(nx, ny);
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.move,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.55),
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'معاينة',
                      style: TextStyle(fontSize: 10, color: Colors.white),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The moving words, clipped to the strip so they appear and leave at its
  /// edges instead of running over the picture.
  Widget _words(double offset, double textW, TextStyle style, String words) {
    return ClipRect(
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: <Widget>[
          Positioned(
            left: offset,
            top: 0,
            bottom: 0,
            width: textW + 2,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                words,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: style,
                textDirection: TextDirection.rtl,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The strip's own surface: a plain colour, or a soft one when the person
/// chose a light colour and the words are dark.
class _StripSurface extends StatelessWidget {
  const _StripSurface({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: child,
    );
  }
}

/// A stand-in for the picture on the reception screen, so the strip is seen
/// over something and not over a white page.
class _SamplePicture extends StatelessWidget {
  const _SamplePicture({required this.covered});

  final bool covered;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF2E4A63), Color(0xFF1B2A38)],
        ),
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: 18,
            top: 22,
            child: Container(
              width: 96,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xFF3E6C8A).withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          Positioned(
            left: 22,
            top: 30,
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xFF5C8CA8).withValues(alpha: 0.35),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: Opacity(
                opacity: 0.28,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const <Widget>[
                    Icon(Icons.image_outlined, size: 22, color: Colors.white),
                    SizedBox(width: 6),
                    Text(
                      'صورة نموذجية',
                      style: TextStyle(fontSize: 12, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The parts of a strip, split where the screen splits it.
///
/// The screen treats a pipe or a line break as a separator and shows the
/// parts one after another, so the preview has to see the same parts; the
/// blank ones are dropped the way the screen drops them.
List<String> tickerSegments(String text) {
  final List<String> parts = text
      .split(RegExp(r'[|\n\r]+'))
      .map((String p) => p.trim())
      .where((String p) => p.isNotEmpty)
      .toList();
  return parts.isEmpty ? <String>[text.trim()] : parts;
}
