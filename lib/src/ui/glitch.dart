import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// A pane coming in, or going out, like a bad signal: torn into horizontal
/// strips that jitter sideways, its outline split into cyan and pink, with
/// static over it.
///
/// The child is painted once. Copies of it would double whatever it costs
/// (a pane's backdrop blur, most of all) for an effect a few frames long.
class Glitch extends StatelessWidget {
  const Glitch({
    super.key,
    required this.progress,
    required this.tick,
    required this.seed,
    required this.shape,
    required this.accent,
    this.collapse = 0,
    required this.child,
  });

  /// From 0, no signal at all, to 1, whole and still.
  final double progress;

  /// Which frame of the flicker this is. The picture holds between ticks, so
  /// it jumps the way a broken signal does rather than shimmering.
  final int tick;

  /// Keeps two panes glitching at once from doing it in step.
  final int seed;

  /// The pane's outline.
  final ShapeBorder shape;
  final Color accent;

  /// From 0 to 1, how far the pane has been squeezed into a line on its way
  /// out, like a picture tube switching off.
  final double collapse;

  final Widget child;

  /// How often the picture changes.
  static const frame = Duration(milliseconds: 45);

  @override
  Widget build(BuildContext context) {
    if (progress >= 1 && collapse <= 0) return child;
    final noise = 1 - progress.clamp(0.0, 1.0);
    final random = math.Random(seed * 7919 + tick);
    // Most frames jump; one in four holds still for a moment.
    final jump = random.nextDouble() < 0.25
        ? 0.0
        : (random.nextDouble() * 2 - 1) * 12 * noise;

    Widget pane = ClipPath(
      clipper: _Torn(progress: progress, seed: seed, tick: tick),
      child: CustomPaint(
        foregroundPainter: _Static(
          noise: noise,
          collapse: collapse,
          seed: seed,
          tick: tick,
          shape: shape,
          accent: accent,
        ),
        child: child,
      ),
    );
    if (collapse > 0) {
      pane = Opacity(
        opacity: (1 - (collapse - 0.75) / 0.25).clamp(0.0, 1.0),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(
            1 + 0.06 * collapse,
            1 - 0.985 * collapse,
            1,
          ),
          child: pane,
        ),
      );
    }
    return Transform.translate(offset: Offset(jump, 0), child: pane);
  }
}

/// The strips of the pane that come through this frame, some of them knocked
/// sideways.
class _Torn extends CustomClipper<Path> {
  const _Torn({required this.progress, required this.seed, required this.tick});

  final double progress;
  final int seed;
  final int tick;

  @override
  Path getClip(Size size) {
    final random = math.Random(seed * 104729 + tick);
    final noise = 1 - progress;
    // Nearly whole, every strip shows and only a few are out of place.
    final shown = progress >= 0.9 ? 1.0 : 0.1 + 0.9 * progress;
    final path = Path();
    for (var top = 0.0; top < size.height;) {
      final height = 2 + random.nextDouble() * 14;
      if (random.nextDouble() < shown) {
        final shift = random.nextDouble() < 0.35
            ? (random.nextDouble() * 2 - 1) * 22 * noise
            : 0.0;
        path.addRect(Rect.fromLTWH(shift, top, size.width, height));
      }
      top += height;
    }
    return path;
  }

  @override
  bool shouldReclip(_Torn old) =>
      old.tick != tick || old.progress != progress || old.seed != seed;
}

/// What the bad signal draws over the pane: its outline twice, pulled apart
/// in cyan and pink, bars of noise, and scanlines.
class _Static extends CustomPainter {
  const _Static({
    required this.noise,
    required this.collapse,
    required this.seed,
    required this.tick,
    required this.shape,
    required this.accent,
  });

  final double noise;
  final double collapse;
  final int seed;
  final int tick;
  final ShapeBorder shape;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed * 15485863 + tick);
    final outline = shape.getOuterPath(Offset.zero & size);

    if (noise > 0) {
      final split = 2 + random.nextDouble() * 7 * noise;
      final rim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas
        ..drawPath(
          outline.shift(Offset(-split, 0)),
          rim..color = Neon.cyan.withValues(alpha: 0.85 * noise),
        )
        ..drawPath(
          outline.shift(Offset(split, 0)),
          rim..color = Neon.pink.withValues(alpha: 0.85 * noise),
        );

      // A path of many rectangles costs one draw; each rectangle on its own
      // would cost several (see the frame-cost notes on Impeller).
      final colours = [accent, Neon.cyan, Neon.pink, Colors.white];
      final bars = 2 + (random.nextDouble() * 7 * noise).round();
      for (var i = 0; i < bars; i++) {
        final width = size.width * (0.08 + random.nextDouble() * 0.5);
        final bar = Rect.fromLTWH(
          random.nextDouble() * (size.width - width),
          random.nextDouble() * size.height,
          width,
          1 + random.nextDouble() * 3,
        );
        canvas.drawPath(
          Path()..addRect(bar),
          Paint()
            ..color = colours[random.nextInt(colours.length)].withValues(
              alpha: (0.35 + random.nextDouble() * 0.5) * noise,
            ),
        );
      }

      final scanlines = Path();
      for (var y = 0.0; y < size.height; y += 3) {
        scanlines.addRect(Rect.fromLTWH(0, y, size.width, 1));
      }
      canvas.drawPath(
        scanlines,
        Paint()..color = Colors.black.withValues(alpha: 0.22 * noise),
      );
    }

    // Squeezed towards a line, the pane burns brighter.
    if (collapse > 0) {
      canvas.drawPath(
        outline,
        Paint()
          ..color = Color.lerp(
            accent,
            Colors.white,
            0.4,
          )!.withValues(alpha: 0.9 * collapse),
      );
    }
  }

  @override
  bool shouldRepaint(_Static old) =>
      old.tick != tick ||
      old.noise != noise ||
      old.collapse != collapse ||
      old.seed != seed ||
      old.accent != accent;
}
