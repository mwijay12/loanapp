import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'motion.dart';

/// The palette from the React Bits component, which happens to be this app's
/// own blues: deep field, near-white, pale sky, cyan.
const List<Color> gradientAsciiColors = <Color>[
  Color(0xFF1E3FD8),
  Color(0xFFF6F8FF),
  Color(0xFFA5D8FF),
  Color(0xFF38BDF8),
];

/// Dimmest to brightest. A brighter cell picks a character further along.
const String gradientAsciiCharacters = ' =+xX0S8#@';

/// Which shape the light takes.
enum AsciiShape {
  /// React Bits' default: a glowing arch with a dark curve under it. For a
  /// card-sized piece of artwork with a shape of its own.
  horizon,

  /// A curtain of light hanging from the top edge that dissolves into the page
  /// below it. For a full-bleed backdrop, where the shape *is* the page and the
  /// content has to read straight through it.
  veil,
}

/// A Flutter port of React Bits' `<GradientASCII />`.
///
/// The original is React plus WebGL: one fragment shader draws a shape of light
/// and a second pass reads that light back as a grid of monospaced characters.
/// LIMS is Flutter and has no React in it, so this is a re-implementation of the
/// *look*, not a wrapper around the component:
///
///  * [HorizonLight] is a direct port of the shader's `horizon` branch — the
///    arch, the sun, the rim, and the curve that keeps the sky from bleeding
///    into the shadow.
///  * The character pass is one `drawAtlas` call over a glyph strip rendered
///    once. Drawing ~700 `TextPainter`s per frame is the difference between a
///    decoration and a stall on the phones these shops actually use.
///
/// Deliberately not ported: the mouse trail and click wave (this is a phone at a
/// counter, not a desktop), the depth-of-field mip tricks, and the GPU grain.
/// Everything that carries the look — palette ramp, density, flicker, drift,
/// the intro decode, reduced motion — is here.
///
/// The animation is bounded and idle-cheap, following the rule the rest of
/// `core/motion` obeys: the intro runs, the field drifts for [GradientAscii.drift],
/// then the last frame stays put instead of redrawing forever behind a form
/// somebody is typing into. A tap wakes it again.
class GradientAscii extends StatefulWidget {
  const GradientAscii({
    super.key,
    this.colors = gradientAsciiColors,
    this.characters = gradientAsciiCharacters,
    this.shape = AsciiShape.horizon,
    this.cellSize = 18,
    this.density = 0.8,
    this.glyphOpacity = 0.85,
    this.gradientOpacity = 0.9,
    this.flicker = 0.34,
    this.softness = 0.5,
    this.scale = 1,
    this.flow = 0.5,
    this.speed = 1,
    this.variation = 10,
    this.intro = true,
    this.drift = const Duration(seconds: 7),
    this.tapBurst = true,
  });

  /// Two to eight colours, from the shadow's edge to the brightest point.
  final List<Color> colors;

  /// Characters from dimmest to brightest.
  final String characters;

  /// Arch on a card, or a curtain behind a page. See [AsciiShape].
  final AsciiShape shape;

  /// Height of one character cell, in logical pixels.
  final double cellSize;

  /// Share of cells that show a character, 0..1.
  final double density;

  /// How strongly the characters stand out, 0..1.
  final double glyphOpacity;

  /// Opacity of the gradient behind the characters, 0..1.
  final double gradientOpacity;

  /// How often characters swap with their neighbours, 0..1.
  final double flicker;

  /// How soft the edge of the shape is, 0..1.
  final double softness;

  /// Size of the shape, 0.4..2.5.
  final double scale;

  /// How much the light wavers as it drifts, 0..2.
  final double flow;

  /// Speed of the drift. 0 holds the shape still.
  final double speed;

  /// A different drift and a different pattern of characters.
  final int variation;

  /// Fades the light in from its source while the characters decode.
  final bool intro;

  /// How long the field keeps drifting after the intro before it rests.
  final Duration drift;

  /// Scrambles the characters around a tap, then settles them again.
  final bool tapBurst;

  @override
  State<GradientAscii> createState() => _GradientAsciiState();
}

class _GradientAsciiState extends State<GradientAscii>
    with SingleTickerProviderStateMixin {
  static const Duration _introLength = Duration(milliseconds: 2400);
  static const Duration _minFrame = Duration(milliseconds: 32);

  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  Duration _lastPaint = Duration.zero;
  double _time = 0;
  double _glyphTime = 0;
  double _intro = 0;
  Offset? _burstAt;
  double _burstAge = 0;

  ui.Image? _atlas;
  List<String> _glyphs = const <String>[];
  double _atlasCellPx = 0;
  String _atlasKey = '';

  @override
  void initState() {
    super.initState();
    _intro = widget.intro ? 0 : 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_syncAtlas());
    // Reduced motion is not a faster version of this: it is one still frame.
    if (!Motion.enabled(context)) {
      _stop();
      return;
    }
    _start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _atlas?.dispose();
    super.dispose();
  }

  void _start() {
    final ticker = _ticker ??= createTicker(_onTick);
    if (ticker.isActive) return;
    _lastTick = Duration.zero;
    ticker.start();
  }

  void _stop() {
    final ticker = _ticker;
    if (ticker != null && ticker.isActive) ticker.stop();
  }

  void _onTick(Duration elapsed) {
    final double dt = _lastTick == Duration.zero
        ? 1 / 60
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0)
            .clamp(0.001, 0.05);
    _lastTick = elapsed;

    _time += dt * widget.speed * 0.5;
    _glyphTime += dt * math.max(widget.speed, 0.15);
    if (_intro < 1) _intro = math.min(1, _intro + dt / (_introLength.inMilliseconds / 1000));
    if (_burstAt != null) {
      _burstAge += dt;
      if (_burstAge > 0.8) _burstAt = null;
    }

    // 30fps, not 60: the field is a slow drift of characters, and a full-screen
    // repaint at 60 would be paid for on every mid-range Android for nothing.
    if (elapsed - _lastPaint >= _minFrame) {
      _lastPaint = elapsed;
      if (mounted) setState(() {});
    }

    // Rests at the end. A still frame behind a login form is the point; a
    // ticker that never stops is the battery drain that made this app feel
    // slow on a shop phone.
    //
    // Measured on the clock, not on the accumulated `dt`: `dt` is clamped so a
    // stalled frame cannot jump the field, which also means a long stall would
    // otherwise keep the ticker alive past its window. If the window closes
    // mid-decode, the field is completed before it stops, so the resting frame
    // is never a half-drawn one.
    final bool drifting = elapsed < widget.drift + _introLength;
    if (!drifting && _burstAt == null) {
      if (_intro < 1) {
        _intro = 1;
        if (mounted) setState(() {});
      }
      _stop();
    }
  }

  void _onTapDown(TapDownDetails details) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    setState(() {
      _burstAt = details.localPosition;
      _burstAge = 0;
    });
    if (Motion.enabled(context)) _start();
  }

  Future<void> _syncAtlas() async {
    // Capped at 2 like the original: past that the glyphs cost texture memory
    // and nobody at arm's length can see the difference.
    final dpr = math.min(MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0, 2.0);
    final glyphs = <String>[];
    for (final rune in widget.characters.runes) {
      final glyph = String.fromCharCode(rune);
      if (!glyphs.contains(glyph)) glyphs.add(glyph);
    }
    if (glyphs.isEmpty) glyphs.add(' ');

    final key = '${widget.characters}|${widget.cellSize}|$dpr';
    if (key == _atlasKey) return;
    _atlasKey = key;

    final cellPx = widget.cellSize * dpr;
    final image = await _renderGlyphStrip(glyphs, cellPx);
    if (!mounted || key != _atlasKey) {
      image?.dispose();
      return;
    }
    final previous = _atlas;
    setState(() {
      _atlas = image;
      _glyphs = glyphs;
      _atlasCellPx = cellPx;
    });
    previous?.dispose();
  }

  /// One strip of every character, white on transparent, at raster size.
  static Future<ui.Image?> _renderGlyphStrip(
    List<String> glyphs,
    double cellPx,
  ) async {
    if (cellPx <= 0) return null;
    final width = cellPx * 0.6;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final style = TextStyle(
      // Monospace keeps the grid even: a proportional face makes the columns
      // wobble and the whole thing reads as noise instead of as a surface.
      fontFamily: 'monospace',
      fontFamilyFallback: const <String>['Roboto Mono', 'Courier New'],
      fontSize: cellPx * 0.78,
      height: 1,
      fontWeight: FontWeight.w300,
      color: const Color(0xFFFFFFFF),
    );
    for (var i = 0; i < glyphs.length; i++) {
      final painter = TextPainter(
        text: TextSpan(text: glyphs[i], style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(i * width + (width - painter.width) / 2,
            (cellPx - painter.height) / 2),
      );
    }
    final picture = recorder.endRecording();
    try {
      return await picture.toImage((width * glyphs.length).ceil(), cellPx.ceil());
    } catch (_) {
      // A host without a rasteriser (some headless tests) still gets the light.
      return null;
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: widget.tapBurst ? _onTapDown : null,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _AsciiPainter(
              shape: widget.shape,
              colors: widget.colors,
              density: widget.density,
              glyphOpacity: widget.glyphOpacity,
              gradientOpacity: widget.gradientOpacity,
              flicker: widget.flicker,
              softness: widget.softness,
              scale: widget.scale,
              flow: widget.flow,
              variation: widget.variation,
              cellSize: widget.cellSize,
              time: _time,
              glyphTime: _glyphTime,
              intro: _intro,
              atlas: _atlas,
              glyphs: _glyphs,
              atlasCellPx: _atlasCellPx,
              burstAt: _burstAt,
              burstAge: _burstAge,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

/// The light behind the characters: React Bits' `horizon` shape, ported.
///
/// Kept separate from the widget and free of `Canvas` so the maths can be
/// asserted in a plain test — a decoration whose only proof is a screenshot is
/// a decoration nobody can tell is broken.
@immutable
class HorizonLight {
  const HorizonLight({
    required this.aspect,
    required this.time,
    this.softness = 0.5,
    this.scale = 1,
    this.flow = 0.5,
  });

  final double aspect;
  final double time;
  final double softness;
  final double scale;
  final double flow;

  /// Brightness at normalised `u` (left to right) and `v` (top to bottom).
  ///
  /// Above the arch is sky: a rim just over the curve, brightest away from the
  /// sun. Below it the arch wins and the value collapses to the shadow, which
  /// is what gives the thing its silhouette.
  double valueAt(double u, double v) {
    final span = 0.5 * math.max(aspect, 1.0);
    final px = (u - 0.5) * aspect;
    // Flutter's y grows downwards; the shader's grows upwards.
    final py = (0.5 - v) / scale;

    final wobble = flow * 0.02 * math.sin((px * 1.7) + time * 0.4);
    final x = (px / span) + wobble;
    final arch = _arch(x, time);
    final edge = py - arch;

    final soft = _lerp(0.05, 0.22, softness);
    final rim = 0.38 * _smoothstep(-soft, 0.42, edge);

    final sunX = 0.08 * math.sin(time * 0.31) * span;
    final dx = (px - sunX) / (0.95 * span);
    final dy = (py - 0.58) / 0.75;
    final spread = math.sqrt(dx * dx + dy * dy);
    final sky = _lerp(0.55, 1.0, _smoothstep(0.2, 0.95, spread));

    final blend = _smoothstep(0.18, 0.62, edge);
    final light = _lerp(rim, sky, blend);

    // Deliberate departure from the shader: it lets the sky stay bright all the
    // way to the top edge, which on a 200px hero reads as static rather than as
    // a horizon. Falling off with height above the arch puts the source back on
    // the curve and leaves the top of the frame calm enough to hold a headline.
    final above = (0.5 - arch) - v;
    final falloff = 1 - 0.66 * _smoothstep(0.0, 0.55, above);
    return (light * falloff).clamp(0.0, 1.0);
  }

  /// Where the dark curve sits at `u`, as a normalised `v`. May fall outside
  /// 0..1 near the edges: the arch dives out of frame there, as in the original.
  double horizonV(double u) {
    final span = 0.5 * math.max(aspect, 1.0);
    final x = ((u - 0.5) * aspect) / span;
    return 0.5 - _arch(x, time);
  }

  static double _arch(double x, double time) =>
      -0.17 - 0.2 * x * x + 0.02 * math.sin(time * 0.6);
}

/// The curtain behind a page: brightest at the top edge, gone before the content
/// starts, with a slow breath in the middle so it is not a flat gradient.
@immutable
class VeilLight {
  const VeilLight({required this.time, this.softness = 0.5});

  final double time;
  final double softness;

  double valueAt(double u, double v) {
    // Where the curtain has finished falling. Kept high on the page on purpose:
    // the characters are the top of the screen, and everything the person is
    // meant to *read* starts below them. Reaching further turns a heading into
    // something to squint through.
    final reach = _lerp(0.22, 0.60, softness);
    // Falls away downwards, and also dims into the very top edge: the bloom
    // sits a little below the status bar, not against the bezel.
    final fall = 1 - _smoothstep(-0.05, reach, v);
    final crown = _smoothstep(-0.10, 0.12, v);
    // Corners stay out of it, or the light reads as a rectangle.
    final dx = (u - 0.5).abs() * 2;
    final edge = 1 - 0.72 * math.pow(dx, 1.35).toDouble();
    // Air. Two slow waves; never enough to read as movement.
    final air = 0.78 +
        0.22 *
            math.sin(u * 6.1 + time * 0.33) *
            math.sin(v * 4.2 - time * 0.21);
    return (fall * crown * edge * air).clamp(0.0, 1.0);
  }
}

class _AsciiPainter extends CustomPainter {
  _AsciiPainter({
    required this.shape,
    required this.colors,
    required this.density,
    required this.glyphOpacity,
    required this.gradientOpacity,
    required this.flicker,
    required this.softness,
    required this.scale,
    required this.flow,
    required this.variation,
    required this.cellSize,
    required this.time,
    required this.glyphTime,
    required this.intro,
    required this.atlas,
    required this.glyphs,
    required this.atlasCellPx,
    required this.burstAt,
    required this.burstAge,
  });

  final AsciiShape shape;
  final List<Color> colors;
  final double density;
  final double glyphOpacity;
  final double gradientOpacity;
  final double flicker;
  final double softness;
  final double scale;
  final double flow;
  final int variation;
  final double cellSize;
  final double time;
  final double glyphTime;
  final double intro;
  final ui.Image? atlas;
  final List<String> glyphs;
  final double atlasCellPx;
  final Offset? burstAt;
  final double burstAge;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final palette = _palette(colors);
    if (shape == AsciiShape.veil) {
      final veil = VeilLight(time: time, softness: softness);
      _paintVeil(canvas, size, palette);
      _paintGlyphs(canvas, size, veil.valueAt, palette);
      return;
    }
    final light = HorizonLight(
      aspect: size.width / size.height,
      time: time,
      softness: softness,
      scale: scale,
      flow: flow,
    );
    _paintLight(canvas, size, light, palette);
    _paintGlyphs(canvas, size, light.valueAt, palette);
  }

  /// A curtain from the top edge: a wash that thins out on its way down, then
  /// nothing. No arch and no rim — the page is the shape here.
  void _paintVeil(Canvas canvas, Size size, List<Color> palette) {
    // A bloom, not a sheet: the colour is strongest where the characters are
    // densest and there is no edge where it stops.
    final centre = Offset(size.width * 0.5, size.height * 0.10);
    final wash = Paint()
      ..shader = ui.Gradient.radial(
        centre,
        size.height * 0.85,
        <Color>[
          palette[0].withValues(alpha: 0.5 * gradientOpacity),
          palette[3 % palette.length].withValues(alpha: 0.12 * gradientOpacity),
          palette[0].withValues(alpha: 0),
        ],
        <double>[0, 0.45, 1],
      );
    canvas.drawRect(Offset.zero & size, wash);
  }

  /// The wash the characters sit on: a sky gradient clipped to above the arch,
  /// a glow on the horizon, and a hairline along the curve itself.
  void _paintLight(
    Canvas canvas,
    Size size,
    HorizonLight light,
    List<Color> palette,
  ) {
    const steps = 40;
    final curve = Path();
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final y = (light.horizonV(u) * size.height)
          .clamp(-size.height * 2, size.height * 2);
      if (i == 0) {
        curve.moveTo(0, y);
      } else {
        curve.lineTo(u * size.width, y);
      }
    }

    // The sky is the region *above* the curve: curve, then up the right edge,
    // across the top, back down the left.
    final skyShape = Path.from(curve)
      ..lineTo(size.width, 0)
      ..lineTo(0, 0)
      ..close();

    final horizonY = light.horizonV(0.5) * size.height;

    canvas.save();
    canvas.clipPath(skyShape);
    final sky = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, horizonY - size.height * 0.85),
        Offset(0, horizonY + size.height * 0.04),
        <Color>[
          palette[0].withValues(alpha: 0),
          palette[0].withValues(alpha: 0.5 * gradientOpacity),
          palette[2 % palette.length].withValues(alpha: 0.35 * gradientOpacity),
        ],
        <double>[0, 0.68, 1],
      );
    canvas.drawRect(Offset.zero & size, sky);

    // Additive, so the glow warms whatever it lands on instead of greying it.
    final sun = Offset(size.width * 0.5, horizonY);
    final glow = Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(
        sun,
        size.height * 0.62,
        <Color>[
          palette[1].withValues(alpha: 0.30 * gradientOpacity),
          palette[2 % palette.length].withValues(alpha: 0.10 * gradientOpacity),
          palette[0].withValues(alpha: 0),
        ],
        <double>[0, 0.45, 1],
      );
    canvas.drawCircle(sun, size.height * 0.62, glow);
    canvas.restore();

    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = palette[1].withValues(alpha: 0.42 * gradientOpacity)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 3);
    canvas.drawPath(curve, rim);
  }

  void _paintGlyphs(
    Canvas canvas,
    Size size,
    double Function(double u, double v) valueAt,
    List<Color> palette,
  ) {
    final image = atlas;
    if (image == null || glyphs.isEmpty || atlasCellPx <= 0) return;

    final cellH = cellSize;
    final cellW = cellH * 0.6;
    if (cellH < 4 || cellW < 2) return;

    final cols = (size.width / cellW).ceil();
    final rows = (size.height / cellH).ceil();
    final offX = (size.width - cols * cellW) / 2;
    final offY = (size.height - rows * cellH) / 2;

    final count = glyphs.length;
    final spriteW = atlasCellPx * 0.6;
    final scaleDown = cellH / atlasCellPx;

    final transforms = <ui.RSTransform>[];
    final rects = <Rect>[];
    final tints = <Color>[];

    for (var row = 0; row < rows; row++) {
      final cy = offY + (row + 0.5) * cellH;
      final v = cy / size.height;
      for (var col = 0; col < cols; col++) {
        final cx = offX + (col + 0.5) * cellW;
        final value = valueAt(cx / size.width, v);
        if (value < 0.04) continue;

        final level = _hash(col * 1.73 + 4.1, row * 1.73);
        final pick = _hash(col.toDouble(), row.toDouble());
        final seed = math.pow(value, 0.75).toDouble();
        final tick = (glyphTime * 9 + level * 9).floorToDouble();
        final wobble = (_hash(col * 2.31, tick * 17.7) - 0.5) * flicker * 0.4 +
            (level - 0.5) * 0.1;
        final tone = (seed + wobble).clamp(0.0, 1.0);

        // Bright areas fill in first; the shadow keeps holes.
        final presence = density * (0.45 + 0.55 * (0.3 + tone * 1.1));
        if (pick > presence) continue;

        var index = (tone * (count - 1)).round().clamp(0, count - 1);

        // The intro decodes from the horizon upwards.
        final order = (1 - value).clamp(0.0, 1.0);
        final reveal = _smoothstep(0, 1, ((intro * 1.45 - order) / 0.45));
        if (reveal <= 0.01) continue;

        var alpha = glyphOpacity * reveal * (0.7 + 0.3 * level);

        // A tap scrambles the cells around the finger and lets them settle.
        final burst = burstAt;
        if (burst != null && count > 1) {
          final dx = cx - burst.dx;
          final dy = cy - burst.dy;
          final reach = math.min(size.width, size.height) * 0.42;
          final distance = math.sqrt(dx * dx + dy * dy);
          if (distance < reach) {
            final strength = (1 - distance / reach) * (1 - burstAge / 0.8);
            if (strength > 0.02) {
              final scramble = _hash(col + burstAge * 31, row + burstAge * 17);
              index = 1 + (scramble * (count - 1)).floor().clamp(0, count - 2);
              alpha = alpha * (1 + strength * 0.6);
            }
          }
        }

        final tint = _ramp(palette, tone);
        final color = tint.withValues(alpha: (tint.a * alpha).clamp(0.0, 1.0));
        if (color.a <= 0.01) continue;

        transforms.add(ui.RSTransform(
          scaleDown,
          0,
          cx - scaleDown * spriteW / 2,
          cy - scaleDown * atlasCellPx / 2,
        ));
        rects.add(Rect.fromLTWH(index * spriteW, 0, spriteW, atlasCellPx));
        tints.add(color);
      }
    }

    if (transforms.isEmpty) return;
    final paint = Paint()..filterQuality = FilterQuality.low;
    canvas.drawAtlas(
      image,
      transforms,
      rects,
      tints,
      BlendMode.srcIn,
      Offset.zero & size,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _AsciiPainter old) =>
      old.time != time ||
      old.intro != intro ||
      old.burstAge != burstAge ||
      old.atlas != atlas ||
      old.shape != shape ||
      old.colors != colors ||
      old.cellSize != cellSize ||
      old.density != density ||
      old.flicker != flicker;
}

// ------------------------------------------------------------------ helpers

const List<Color> _fallbackPalette = <Color>[
  Color(0xFF1E3FD8),
  Color(0xFFF6F8FF),
  Color(0xFFA5D8FF),
];

List<Color> _palette(List<Color> source) {
  final colors = source.isEmpty
      ? _fallbackPalette
      : source.where((color) => color.a > 0).take(8).toList();
  if (colors.isEmpty) return _fallbackPalette;
  if (colors.length == 1) return <Color>[colors.first, colors.first];
  return colors;
}

/// The shader's `tone()`: a colour off the ramp, with the alpha that fades the
/// dimmest end out rather than painting it black.
Color _ramp(List<Color> palette, double tone) {
  final x = _smoothstep(0.3, 1.0, tone) * (palette.length - 1);
  final index = x.floor().clamp(0, palette.length - 1);
  final fraction = (x - index).clamp(0.0, 1.0);
  final color = Color.lerp(
    palette[index],
    palette[math.min(index + 1, palette.length - 1)],
    fraction,
  )!;
  return color.withValues(alpha: _smoothstep(0.0, 0.38, tone));
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _smoothstep(double edge0, double edge1, double x) {
  if (edge1 == edge0) return x < edge0 ? 0 : 1;
  final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Cheap and stable: the exact distribution does not matter, only that a cell
/// keeps the same number frame to frame.
double _hash(double x, double y) {
  final v = math.sin(x * 127.1 + y * 311.7) * 43758.5453;
  return v - v.floorToDouble();
}
