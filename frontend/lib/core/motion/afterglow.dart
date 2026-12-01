/// The moment something worked, given a light of its own.
///
/// A shop till already tells the cashier that a payment landed: the balance
/// changes, a toast slides in, and the row moves to the top of the ledger. What
/// none of that says is *which* numbers moved. The balance is a different string
/// one frame later, and a person counting money at a counter does not read two
/// numbers and subtract them — they need the change to be pointed at.
///
/// This is that pointer. `play(update)` runs the update at once, under a still
/// copy of the old content, then sends a band of light across the element from
/// wherever the finger last was. The copy dissolves grain by grain just behind
/// the bright front, so the new value is revealed where the old one was instead
/// of replacing it. Anything wrapped in [Glint] then catches the light once, in
/// the order the light reached it.
///
/// Three deliberate differences from the React component this is modelled on:
///
///  1. **No text diffing.** The React version compares every text node before
///     and after the update to find what changed. Flutter has no cheap, honest
///     equivalent — a widget is not a DOM node, and walking render objects to
///     diff strings would break on any `RichText`, `Text.rich`, or wrapped
///     control. Instead the caller wraps the few values it knows changed in
///     [Glint]. That is explicit, costs nothing when idle, and cannot glint the
///     wrong thing — a static label never lights up.
///  2. **One painter, no shader program.** The React version runs a WebGL
///     fragment shader. Here the band, the edge and the dust are drawn with
///     `Canvas` primitives each frame. That keeps it working on every renderer
///     (including Flutter web without WebGL) and adds no dependency, at the cost
///     of being a 2D approximation of that shader rather than the same code.
///  3. **The copy can be missing.** `RenderRepaintBoundary.toImage` is not
///     available on every backend. When it fails, the light, the edge and the
///     glint still run; only the dissolve of the old content is skipped. The
///     element is never left blank waiting for a snapshot that is not coming.
///
/// Everything here is finite and driven by one `AnimationController`, so
/// `pumpAndSettle` returns, and nothing redraws between plays.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'motion.dart';

/// Where the light starts.
///
/// [press] reads the last pointer-down inside the element; when there was none
/// (a light triggered by a keyboard shortcut, or by an update that arrived over
/// the network) it falls back to the bottom edge, which is where a horizon
/// enters a card in this app's other transitions.
enum AfterglowOrigin { press, center, top, bottom, left, right }

/// The clock the light runs on.
///
/// Kept here rather than in `Motion` because these are one effect's internal
/// beats, not the app's shared rhythm: [sweep] is how long the front takes to
/// cross, [total] is when the dust is gone. `Motion`'s four durations describe
/// state changes a person initiates; this one describes a single celebration
/// they watch once.
abstract final class AfterglowTiming {
  /// The front crosses the element, then the dust fades out. Everything is gone
  /// at two seconds, which is the ceiling for something the person did not ask
  /// to see twice.
  static const Duration total = Duration(milliseconds: 2000);

  /// The front's own travel. It leaves the pressed control fast and slows into
  /// the far edge, so the first third reads as a reaction and the rest as a
  /// settle. 1.1s of the 2s.
  static const Duration sweep = Duration(milliseconds: 1100);

  /// How long one changed value holds the light once it has been reached.
  static const Duration glint = Duration(milliseconds: 820);

  /// Stagger between values, scaled by how far each one is from the origin.
  /// Four steps is the cap: a long list must not keep glinting after the light
  /// has left.
  static const Duration glintStep = Duration(milliseconds: 40);
}

/// The default palette: warm ahead of the front, its fringe, clear blue behind.
const List<Color> _defaultColors = <Color>[
  Color(0xFFFFB347),
  Color(0xFFFF4F8B),
  Color(0xFF3D8BFF),
];

/// Wraps one element — a card, a pill, a tile, a row — and gives it a light.
///
/// ```dart
/// final glow = GlobalKey<AfterglowState>();
///
/// await glow.currentState?.play(() {
///   ref.read(loansProvider.notifier).recordPayment(loan.id, amount);
/// });
///
/// Afterglow(
///   key: glow,
///   child: BalanceCard(loan: loan),
/// )
/// ```
///
/// The light takes the size and corner radius of [child] and is clipped to it,
/// so the child must be a single, opaque surface: a transparent element would
/// show the light through it.
class Afterglow extends StatefulWidget {
  const Afterglow({
    super.key,
    required this.child,
    this.origin = AfterglowOrigin.press,
    this.originPoint,
    this.colors = _defaultColors,
    this.radius = 20,
    this.glint = true,
    this.onDark,
    this.autoplay = false,
    this.onFinish,
  }) : assert(colors.length == 3, 'Afterglow takes exactly three colours');
  // `originPoint` is not asserted here on purpose: this constructor is `const`,
  // and `param.dx` is a getter, which a const assert cannot evaluate. It is
  // clamped where it is used instead, so an out-of-range point lands on the
  // edge rather than throwing in a release build.

  /// One element. Its size and corner radius become the light's shape.
  final Widget child;

  /// Where the light starts. See [AfterglowOrigin].
  final AfterglowOrigin origin;

  /// An exact start point, 0 to 1 on both axes, overriding [origin]. The light
  /// leaves this point in a ring.
  final Offset? originPoint;

  /// Warm ahead of the front, its fringe, and clear light behind. Any colours.
  final List<Color> colors;

  /// Corner radius of the element, so the light does not square off a rounded
  /// card. Defaults to the app's card radius.
  final double radius;

  /// Let values wrapped in [Glint] catch the light once the dissolve has passed
  /// them. Switch off for advice-only surfaces where nothing changed.
  final bool glint;

  /// Whether the surface is dark. On dark, light is added (plus blend); on
  /// light, white light is invisible, so it is laid on as colour instead.
  /// Defaults to the theme's brightness.
  final bool? onDark;

  /// Run the light once as soon as the element is laid out — for a surface that
  /// has just appeared (a receipt, a cleared balance) rather than one that
  /// changed. The copy of the "old" content is identical in that case, so the
  /// dissolve is invisible by design.
  final bool autoplay;

  /// Called when the light has gone, however it ended.
  final VoidCallback? onFinish;

  @override
  State<Afterglow> createState() => AfterglowState();
}

/// The handle a caller holds with `GlobalKey<AfterglowState>`.
class AfterglowState extends State<Afterglow>
    with SingleTickerProviderStateMixin {
  final GlobalKey _anchorKey = GlobalKey();
  final ValueNotifier<int> _glintTick = ValueNotifier<int>(0);

  late final AnimationController _sweep;

  Completer<void>? _playCompleter;

  /// Bumped on every play so a snapshot that arrives late cannot attach itself
  /// to a later light, or to no light at all.
  int _run = 0;
  bool _active = false;
  bool _started = false;
  bool _reportedFinish = false;
  ui.Image? _snapshot;

  Offset _origin = const Offset(0.5, 1);
  _SweepAxis _axis = _SweepAxis.up;

  /// The last pointer-down inside the element, in local pixels. Kept as a
  /// position rather than a normalised point because the element can be laid
  /// out again between the press and the play (a keyboard opening, a list
  /// reflowing), and its size at press time would then be the wrong divisor.
  Offset? _pressLocal;

  @override
  void initState() {
    super.initState();
    // Built here rather than lazily: `dispose` has to be able to dispose it
    // even on an element that was never played, and touching a late field
    // there would create a ticker while the state is being torn down.
    _sweep = AnimationController(
      vsync: this,
      duration: AfterglowTiming.total,
    )..addStatusListener(_onStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.autoplay) return;
    // The copy is taken from the first painted frame, so the play has to wait
    // for layout. A post-frame callback is the only honest place for that.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) play();
    });
  }

  @override
  void dispose() {
    // A pending play must not leave a caller awaiting forever, and a decoded
    // snapshot is native memory: both are released here rather than in the
    // widget's own frame.
    _playCompleter?.complete();
    _playCompleter = null;
    _sweep.dispose();
    _snapshot?.dispose();
    _snapshot = null;
    _glintTick.dispose();
    super.dispose();
  }

  /// Runs [update] at once under a copy of what is on screen now, sends the
  /// light across, and completes when the light has gone.
  ///
  /// Calling it while a light is running ends that one immediately — its copy
  /// of the old content goes, its future completes — and starts over, so a
  /// double tap cannot leave two lights fighting over one element.
  ///
  /// With reduced motion on, this is exactly `update()`: no copy, no light, no
  /// wait. The person asked for the answer, not the celebration.
  Future<void> play([VoidCallback? update]) {
    if (!mounted) {
      update?.call();
      return Future<void>.value();
    }
    if (!Motion.enabled(context)) {
      update?.call();
      return Future<void>.value();
    }

    _finishPlay();

    final run = ++_run;
    final completer = Completer<void>();
    _playCompleter = completer;

    final size = _measure();
    final start = _resolveOrigin(size);

    // The snapshot has to be requested *before* the update runs: the layer is
    // captured at the moment of the call, which is the only moment it still
    // holds the old content. The future itself is not awaited — the light must
    // not wait for the rasteriser, and on a renderer without `toImage` it never
    // arrives at all.
    final capture = _capture(size);

    _origin = start.point;
    _axis = start.axis;

    setState(() {
      _active = true;
      _reportedFinish = false;
      _snapshot?.dispose();
      _snapshot = null;
    });

    try {
      update?.call();
    } finally {
      // Even a throwing update gets its light: the element must not be left
      // frozen under a copy of the old content whose animation never starts.
      if (mounted) {
        // The tick is what every [Glint] inside is listening for. It is sent
        // before the first frame so a glint can measure itself against the
        // origin that play just resolved.
        if (widget.glint) _glintTick.value = _glintTick.value + 1;
        _sweep.forward(from: 0);
      }
    }

    capture?.then<void>((image) {
      if (!mounted || run != _run || !_active) {
        image.dispose();
        return;
      }
      setState(() => _snapshot = image);
    }, onError: (Object _) {
      // No snapshot on this renderer: the light and the glint still run.
    });

    return completer.future;
  }

  /// Whether a light is on screen right now. A caller that wants to avoid a
  /// second sweep can ask before starting one.
  bool get isPlaying => _active;

  // --------------------------------------------------------------- internals

  void _onPointerDown(PointerDownEvent event) {
    _pressLocal = event.localPosition;
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finishPlay();
  }

  void _finishPlay() {
    if (!_active) {
      // Still release a waiting caller: `play` may have been started before the
      // first frame in a test, where `_active` was never set.
      final stuck = _playCompleter;
      _playCompleter = null;
      stuck?.complete();
      return;
    }
    final completer = _playCompleter;
    _playCompleter = null;
    if (mounted) {
      setState(() {
        _active = false;
        _snapshot?.dispose();
        _snapshot = null;
      });
    } else {
      // Unmounted mid-light: the element is gone, so the copy is released
      // directly rather than through a rebuild that will never happen.
      _active = false;
      _snapshot?.dispose();
      _snapshot = null;
    }
    completer?.complete();
    if (!_reportedFinish) {
      _reportedFinish = true;
      widget.onFinish?.call();
    }
  }

  Size? _measure() {
    final render = _anchorKey.currentContext?.findRenderObject();
    if (render is RenderBox && render.hasSize && !render.size.isEmpty) {
      return render.size;
    }
    return null;
  }

  Future<ui.Image>? _capture(Size? size) {
    final render = _anchorKey.currentContext?.findRenderObject();
    if (render is! RenderRepaintBoundary || size == null) return null;
    final ratio = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    // Two device pixels is the point of diminishing returns: the copy is
    // dissolving under a band of light, not being read, and a phone with a 3x
    // screen would pay 2.25x the memory for pixels nobody sees.
    final clamped = ratio.clamp(1.0, 2.0).toDouble();
    try {
      return render.toImage(pixelRatio: clamped);
    } catch (_) {
      return null;
    }
  }

  _ResolvedOrigin _resolveOrigin(Size? size) {
    final point = widget.originPoint;
    if (point != null) {
      return _ResolvedOrigin(
        axis: _SweepAxis.radial,
        point: Offset(
          point.dx.clamp(0.0, 1.0).toDouble(),
          point.dy.clamp(0.0, 1.0).toDouble(),
        ),
      );
    }
    if (widget.origin == AfterglowOrigin.press) {
      final press = _pressLocal;
      if (press != null && size != null) {
        return _ResolvedOrigin(
          axis: _SweepAxis.radial,
          point: Offset(
            (press.dx / size.width).clamp(0.0, 1.0).toDouble(),
            (press.dy / size.height).clamp(0.0, 1.0).toDouble(),
          ),
        );
      }
      return const _ResolvedOrigin(
          axis: _SweepAxis.up, point: Offset(0.5, 1));
    }
    if (widget.origin == AfterglowOrigin.center) {
      return const _ResolvedOrigin(
          axis: _SweepAxis.radial, point: Offset(0.5, 0.5));
    }
    if (widget.origin == AfterglowOrigin.top) {
      return const _ResolvedOrigin(
          axis: _SweepAxis.down, point: Offset(0.5, 0));
    }
    if (widget.origin == AfterglowOrigin.bottom) {
      return const _ResolvedOrigin(axis: _SweepAxis.up, point: Offset(0.5, 1));
    }
    if (widget.origin == AfterglowOrigin.left) {
      return const _ResolvedOrigin(
          axis: _SweepAxis.right, point: Offset(0, 0.5));
    }
    return const _ResolvedOrigin(axis: _SweepAxis.left, point: Offset(1, 0.5));
  }

  @override
  Widget build(BuildContext context) {
    final dark =
        widget.onDark ?? (Theme.of(context).brightness == Brightness.dark);

    return AfterglowScope(
      anchor: _anchorKey,
      tick: _glintTick,
      origin: _origin,
      colors: widget.colors,
      child: Listener(
        // Translucent: the light needs to know where the finger landed without
        // taking the tap away from the button that was pressed.
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        child: AnimatedBuilder(
          animation: _sweep,
          // The child is passed through: a sweep must not rebuild the card it
          // is sweeping, only the two layers painted above it.
          child: RepaintBoundary(key: _anchorKey, child: widget.child),
          builder: (context, child) {
            return Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                child!,
                if (_active) ...<Widget>[
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: CustomPaint(
                          painter: _OldContentPainter(
                            image: _snapshot,
                            progress: _sweep.value,
                            axis: _axis,
                            origin: _origin,
                            radius: widget.radius,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _LightPainter(
                          progress: _sweep.value,
                          axis: _axis,
                          origin: _origin,
                          colors: widget.colors,
                          radius: widget.radius,
                          onDark: dark,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Makes the light's beats visible to [Glint] widgets inside the element.
class AfterglowScope extends InheritedWidget {
  const AfterglowScope({
    super.key,
    required this.anchor,
    required this.tick,
    required this.origin,
    required this.colors,
    required super.child,
  });

  /// The element being swept, so a [Glint] can measure how far it is from the
  /// origin and wait its turn.
  final GlobalKey anchor;

  /// Incremented once per play. Every [Glint] listens to it.
  final ValueNotifier<int> tick;

  /// The origin of the current (or last) sweep, normalised to the element.
  final Offset origin;

  /// The palette of the sweep, so a glint is made of the same light.
  final List<Color> colors;

  static AfterglowScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AfterglowScope>();

  /// How long this glint should wait, from how far its own centre is from where
  /// the light started. Far values catch the light later — which is the whole
  /// point of a glint that ripples outwards.
  Duration delayFor(BuildContext context) {
    final anchorRender = anchor.currentContext?.findRenderObject();
    final render = context.findRenderObject();
    if (anchorRender is! RenderBox ||
        !anchorRender.attached ||
        !anchorRender.hasSize ||
        render is! RenderBox ||
        !render.attached ||
        !render.hasSize) {
      return Duration.zero;
    }
    final centre = render.localToGlobal(render.size.center(Offset.zero));
    final start = anchorRender.localToGlobal(Offset(
      origin.dx * anchorRender.size.width,
      origin.dy * anchorRender.size.height,
    ));
    final longest = anchorRender.size.longestSide;
    if (longest <= 0) return Duration.zero;
    final fraction =
        ((centre - start).distance / longest).clamp(0.0, 1.0).toDouble();
    final steps = (fraction * 4).round();
    return AfterglowTiming.glintStep * steps;
  }

  @override
  bool updateShouldNotify(AfterglowScope oldWidget) =>
      tick != oldWidget.tick ||
      origin != oldWidget.origin ||
      colors != oldWidget.colors;
}

/// A value that catches the light when the element around it is swept.
///
/// Wrap only what actually changed: the balance that dropped, the total that
/// moved, the receipt number that is new. A label never wrapped is never
/// glinted, so the effect cannot point at something that stayed the same.
///
/// Outside an [Afterglow] this is its child, unchanged and free.
class Glint extends StatefulWidget {
  const Glint({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<Glint> createState() => _GlintState();
}

class _GlintState extends State<Glint> with SingleTickerProviderStateMixin {
  /// Built with the widget, not with the first light.
  ///
  /// An earlier version created it inside the tick handler, and the shader
  /// never appeared: starting a light does not rebuild the *outer* `Glint`
  /// widget, so `build` kept returning the plain child and the new
  /// `AnimatedBuilder` was never in the tree to hear the controller. Idle it
  /// costs a ticker that is not running, which is nothing next to a layer that
  /// silently does not exist.
  late final AnimationController _controller;
  AfterglowScope? _scope;

  @override
  void initState() {
    super.initState();
    // In `initState`, not lazily in `dispose`'s reach: creating a ticker asks
    // `TickerMode` for its notifier, and that lookup is not legal once the
    // element is being torn down.
    _controller = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AfterglowScope.maybeOf(context);
    if (identical(scope, _scope)) return;
    _scope?.tick.removeListener(_onLight);
    _scope = scope;
    scope?.tick.addListener(_onLight);
  }

  @override
  void dispose() {
    _scope?.tick.removeListener(_onLight);
    _controller.dispose();
    super.dispose();
  }

  void _onLight() {
    if (!mounted || !widget.enabled) return;
    final scope = _scope;
    if (scope == null) return;
    if (!Motion.enabled(context)) return;

    // The delay is folded into the controller's own duration rather than a
    // timer, so this stays one finite animation that `pumpAndSettle` can see
    // the end of.
    final delay = scope.delayFor(context);
    final total = delay + AfterglowTiming.glint;
    _controller
      ..duration = total
      ..forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final value = _controller.value;
        // Both ends are calm: before the band arrives and after it has passed,
        // the value is exactly its own widget, with no shader layer at all.
        if (value <= 0 || value >= 1) return child!;
        final progress = Curves.easeInOut.transform(value);
        final envelope = math.sin(math.pi * value).clamp(0.0, 1.0).toDouble();
        return ShaderMask(
          // `srcATop` keeps the glyphs' shape and lets the band's alpha decide
          // how much of the light replaces their own colour there — so the
          // value tints as the band passes over it and is untouched outside it.
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) =>
              _glintShader(rect, progress, envelope, _scope?.colors),
          child: child,
        );
      },
    );
  }
}

Shader _glintShader(
  Rect rect,
  double progress,
  double envelope,
  List<Color>? palette,
) {
  final colors = (palette != null && palette.length == 3) ? palette : _defaultColors;
  const band = 0.42;
  final front = -band + (1 + band * 2) * progress;
  final raw = <double>[
    front - band,
    front - band * 0.55,
    front - band * 0.12,
    front + band * 0.18,
    front + band,
  ];
  // Gradient stops must be ordered and inside 0..1; clamping an already ordered
  // list keeps it ordered, so this is a clamp rather than a sort.
  final stops = <double>[];
  var previous = 0.0;
  for (final stop in raw) {
    final value = stop.clamp(previous, 1.0).toDouble();
    stops.add(value);
    previous = value;
  }
  final lit = <Color>[
    colors[2].withAlpha(0),
    colors[2].withAlpha((0.72 * envelope * 255).round()),
    colors[1].withAlpha((0.9 * envelope * 255).round()),
    colors[0].withAlpha((0.85 * envelope * 255).round()),
    colors[0].withAlpha(0),
  ];
  return ui.Gradient.linear(rect.topLeft, rect.topRight, lit, stops);
}

// --------------------------------------------------------------------- sweep

enum _SweepAxis { up, down, left, right, radial }

class _ResolvedOrigin {
  const _ResolvedOrigin({required this.axis, required this.point});

  final _SweepAxis axis;
  final Offset point;
}

/// Turns the element's size and the origin into "how far along is this point",
/// normalised so 1.0 is the far edge (or the farthest corner, in a ring).
class _Sweep {
  const _Sweep({required this.axis, required this.origin, required this.size});

  final _SweepAxis axis;
  final Offset origin;
  final Size size;

  Offset get centre =>
      Offset(origin.dx * size.width, origin.dy * size.height);

  double get maxRadius {
    final from = centre;
    var max = 0.0;
    for (final corner in <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ]) {
      final distance = (corner - from).distance;
      if (distance > max) max = distance;
    }
    return max < 1 ? 1 : max;
  }

  double distance(Offset point) {
    switch (axis) {
      case _SweepAxis.up:
        return size.height <= 0 ? 1.0 : (size.height - point.dy) / size.height;
      case _SweepAxis.down:
        return size.height <= 0 ? 1.0 : point.dy / size.height;
      case _SweepAxis.right:
        return size.width <= 0 ? 1.0 : point.dx / size.width;
      case _SweepAxis.left:
        return size.width <= 0 ? 1.0 : (size.width - point.dx) / size.width;
      case _SweepAxis.radial:
        return (point - centre).distance / maxRadius;
    }
  }

  /// The rectangle the grain band can occupy between two distances. Iterating
  /// cells only inside this box is what keeps a whole-card sweep cheap: without
  /// it every frame would visit every 7-pixel square of the card.
  Rect bandBox(double from, double to) {
    final w = size.width;
    final h = size.height;
    switch (axis) {
      case _SweepAxis.up:
        return Rect.fromLTRB(0, h - to * h, w, h - from * h);
      case _SweepAxis.down:
        return Rect.fromLTRB(0, from * h, w, to * h);
      case _SweepAxis.right:
        return Rect.fromLTRB(from * w, 0, to * w, h);
      case _SweepAxis.left:
        return Rect.fromLTRB(w - to * w, 0, w - from * w, h);
      case _SweepAxis.radial:
        return Rect.fromCircle(center: centre, radius: to * maxRadius);
    }
  }
}

/// 0 at the start of the play, 1.14 once the front has reached the farthest
/// corner.
///
/// The shape is exponential rather than a Bezier: two thirds of the distance
/// inside the first 320ms, the rest over the remaining 800ms, never quite
/// stopping. A plain `easeOutQuart` cleared the whole card in 450ms, which left
/// the dissolve too quick to read — the light arrived before the eye could
/// follow the old value out.
double _frontAt(double progress) {
  final t = (progress /
          (AfterglowTiming.sweep.inMilliseconds /
              AfterglowTiming.total.inMilliseconds))
      .clamp(0.0, 1.0)
      .toDouble();
  return 1.14 * (1 - math.exp(-3.2 * t));
}

/// Overall opacity of the drawn light: up quickly, then away over the second
/// half. The dust and the edge use the same envelope so they leave together.
double _envelopeAt(double progress) {
  final rise = (progress / 0.05).clamp(0.0, 1.0).toDouble();
  // It leaves as the front reaches the far edge and is gone by 1.7s, which
  // leaves the dust to finish on its own before the two-second mark.
  final fall = ((0.86 - progress) / 0.30).clamp(0.0, 1.0).toDouble();
  return (rise * fall).clamp(0.0, 1.0).toDouble();
}

/// Deterministic hash in 0..1 for a cell. A dissolve that shimmered differently
/// every frame would read as noise rather than as grain, and a `Random` seeded
/// per paint would do exactly that.
double _cellNoise(int x, int y) {
  var hash = x * 374761393 + y * 668265263;
  hash = (hash ^ (hash >> 13)) * 1274126177;
  hash = hash ^ (hash >> 16);
  return (hash & 0x7fffffff) / 0x7fffffff;
}

// ------------------------------------------------------- old content painter

/// The copy of the old content, punched away just behind the front.
class _OldContentPainter extends CustomPainter {
  const _OldContentPainter({
    required this.image,
    required this.progress,
    required this.axis,
    required this.origin,
    required this.radius,
  });

  final ui.Image? image;
  final double progress;
  final _SweepAxis axis;
  final Offset origin;
  final double radius;

  static const double _band = 0.17;
  static const double _cell = 7;

  @override
  void paint(Canvas canvas, Size size) {
    final source = image;
    if (source == null || size.isEmpty) return;

    final sweep = _Sweep(axis: axis, origin: origin, size: size);
    final front = _frontAt(progress);
    final rrect =
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));

    canvas.save();
    canvas.clipRRect(rrect);
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );

    final punch = Paint()
      ..blendMode = BlendMode.dstOut
      ..color = const Color(0xFF000000);

    // Everything the light has already passed is gone. One shape, not a grid:
    // the grain band below is what makes its edge dissolve rather than tear.
    _punchSolid(
        canvas, sweep, (front - _band).clamp(0.0, 1.2).toDouble(), size, punch);
    _punchGrain(canvas, sweep, front, size, punch);

    canvas.restore();
    canvas.restore();
  }

  void _punchSolid(
    Canvas canvas,
    _Sweep sweep,
    double reach,
    Size size,
    Paint punch,
  ) {
    if (reach <= 0) return;
    switch (axis) {
      case _SweepAxis.up:
        canvas.drawRect(
            Rect.fromLTRB(0, size.height * (1 - reach), size.width, size.height),
            punch);
        break;
      case _SweepAxis.down:
        canvas.drawRect(
            Rect.fromLTRB(0, 0, size.width, size.height * reach), punch);
        break;
      case _SweepAxis.right:
        canvas.drawRect(
            Rect.fromLTRB(0, 0, size.width * reach, size.height), punch);
        break;
      case _SweepAxis.left:
        canvas.drawRect(
            Rect.fromLTRB(size.width * (1 - reach), 0, size.width, size.height),
            punch);
        break;
      case _SweepAxis.radial:
        canvas.drawCircle(sweep.centre, reach * sweep.maxRadius, punch);
        break;
    }
  }

  void _punchGrain(
    Canvas canvas,
    _Sweep sweep,
    double front,
    Size size,
    Paint punch,
  ) {
    final from = front - _band;
    if (front <= 0) return;
    final box = sweep
        .bandBox(from < 0 ? 0 : from, front > 1.14 ? 1.14 : front)
        .intersect(Offset.zero & size);
    if (box.isEmpty) return;

    final firstRow = (box.top / _cell).floor();
    final lastRow = (box.bottom / _cell).ceil();
    final firstColumn = (box.left / _cell).floor();
    final lastColumn = (box.right / _cell).ceil();

    for (var row = firstRow; row <= lastRow; row++) {
      for (var column = firstColumn; column <= lastColumn; column++) {
        final rect = Rect.fromLTWH(
            column * _cell, row * _cell, _cell + 0.5, _cell + 0.5);
        final along = (front - sweep.distance(rect.center)) / _band;
        if (along <= 0) continue;
        // at the leading edge only a few grains have gone; by the trailing edge
        // every one has, which is what makes the change travel with the light
        // instead of switching under it.
        if (along >= 1 || _cellNoise(column, row) < along) {
          canvas.drawRect(rect, punch);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_OldContentPainter old) =>
      old.image != image ||
      old.progress != progress ||
      old.axis != axis ||
      old.origin != origin ||
      old.radius != radius;
}

// ------------------------------------------------------------- light painter

/// The band itself: warm ahead, white-hot at the front, clear blue behind,
/// with dust in the wake and an iridescent edge.
class _LightPainter extends CustomPainter {
  const _LightPainter({
    required this.progress,
    required this.axis,
    required this.origin,
    required this.colors,
    required this.radius,
    required this.onDark,
  });

  final double progress;
  final _SweepAxis axis;
  final Offset origin;
  final List<Color> colors;
  final double radius;
  final bool onDark;

  static const Color _white = Color(0xFFFFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final envelope = _envelopeAt(progress);
    if (envelope <= 0.002) return;

    final sweep = _Sweep(axis: axis, origin: origin, size: size);
    final front = _frontAt(progress);
    final rrect =
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));

    canvas.save();
    canvas.clipRRect(rrect);
    // On a dark surface the light is added to what is already there; on a light
    // one white light shows nothing at all, so it is laid on as colour.
    canvas.saveLayer(
      Offset.zero & size,
      Paint()..blendMode = onDark ? BlendMode.plus : BlendMode.srcOver,
    );
    _paintBand(canvas, sweep, size, front, envelope);
    _paintFront(canvas, sweep, size, front, envelope);
    _paintDust(canvas, sweep, front, envelope, progress);
    canvas.restore();

    _paintEdge(canvas, rrect, front, envelope);
    canvas.restore();
  }

  void _paintBand(
    Canvas canvas,
    _Sweep sweep,
    Size size,
    double front,
    double envelope,
  ) {
    // A ring is a band seen end-on, so it is narrower than a horizon. Both are
    // measured back from the front, which keeps the white line on the front
    // rather than on a fixed offset from the edge.
    final behind = axis == _SweepAxis.radial ? 0.18 : 0.28;
    final ahead = axis == _SweepAxis.radial ? 0.09 : 0.12;
    final from = math.max(0.0, front - behind).toDouble();
    final to = math.min(1.2, front + ahead).toDouble();
    final span = math.max(0.0001, to - from).toDouble();

    double along(double distance) =>
        ((distance - from) / span).clamp(0.0, 1.0).toDouble();

    final lit = <Color>[
      colors[2].withAlpha(0),
      colors[2].withAlpha((0.22 * envelope * 255).round()),
      colors[1].withAlpha((0.45 * envelope * 255).round()),
      _white.withAlpha((0.85 * envelope * 255).round()),
      colors[0].withAlpha((0.38 * envelope * 255).round()),
      colors[0].withAlpha(0),
    ];
    // Where each colour sits, as a distance along the sweep.
    final edges = <double>[
      from,
      front - 0.6 * behind,
      front - 0.2 * behind,
      front,
      front + 0.35 * ahead,
      to,
    ];

    final Shader shader;
    if (axis == _SweepAxis.radial) {
      // A ring is measured from its centre, so the stops are the distances
      // themselves; the linear case has to rescale them to the gradient's
      // start and end points or a band that starts off-card would stretch.
      shader = ui.Gradient.radial(
        sweep.centre,
        math.max(1.0, sweep.maxRadius).toDouble(),
        lit,
        <double>[
          for (final edge in edges) edge.clamp(0.0, 1.0).toDouble(),
        ],
      );
    } else {
      final stops = <double>[
        for (final edge in edges) along(edge),
      ];
      final start = _pointAt(sweep, size, from);
      final end = _pointAt(sweep, size, to);
      // A zero-length gradient throws; a card narrower than the band can reach
      // this on its first frame.
      if ((end - start).distance < 0.5) return;
      shader = ui.Gradient.linear(start, end, lit, stops);
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = shader,
    );
  }

  /// The white-hot front line. Blurred rather than drawn as a hairline: a hard
  /// 1px line on a phone reads as a rendering seam.
  void _paintFront(
    Canvas canvas,
    _Sweep sweep,
    Size size,
    double front,
    double envelope,
  ) {
    if (front <= 0) return;
    final paint = Paint()
      ..color = _white.withAlpha((0.55 * envelope * 255).round())
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7)
      ..strokeWidth = 3;

    if (axis == _SweepAxis.radial) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawCircle(sweep.centre, front * sweep.maxRadius, paint);
      return;
    }

    final point = _pointAt(sweep, size, front);
    final horizontal = axis == _SweepAxis.up || axis == _SweepAxis.down;
    if (horizontal) {
      canvas.drawLine(Offset(0, point.dy), Offset(size.width, point.dy), paint);
    } else {
      canvas.drawLine(Offset(point.dx, 0), Offset(point.dx, size.height), paint);
    }
  }

  void _paintDust(
    Canvas canvas,
    _Sweep sweep,
    double front,
    double envelope,
    double progress,
  ) {
    for (var i = 0; i < 34; i++) {
      final point = Offset(
        _cellNoise(i, 7) * sweep.size.width,
        _cellNoise(i, 13) * sweep.size.height,
      );
      final since = front - sweep.distance(point);
      if (since <= 0 || since > 0.40) continue;
      final life = 1 - since / 0.40;
      final twinkle = 0.55 + 0.45 * math.sin(progress * 9 + i * 1.7);
      final alpha = (envelope * life * twinkle * (onDark ? 0.9 : 0.55))
          .clamp(0.0, 1.0);
      if (alpha <= 0.01) continue;
      final tint = i.isEven ? colors[0] : colors[2];
      canvas.drawCircle(
        point,
        0.7 + _cellNoise(i, 29) * 1.5,
        Paint()..color = tint.withAlpha((alpha * 255).round()),
      );
    }
  }

  /// The element's own edge, lit in turn as the front reaches it and fading on
  /// the far side last.
  void _paintEdge(Canvas canvas, RRect rrect, double front, double envelope) {
    final reach = ((front - 0.30) / 0.75).clamp(0.0, 1.0);
    final alpha = (0.5 * envelope * reach).clamp(0.0, 1.0);
    if (alpha <= 0.004) return;
    final tint = Color.lerp(colors[2], colors[1], 0.5) ?? colors[1];
    canvas.drawRRect(
      rrect.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5)
        ..color = tint.withAlpha((alpha * 255).round()),
    );
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      old.progress != progress ||
      old.axis != axis ||
      old.origin != origin ||
      old.colors != colors ||
      old.radius != radius ||
      old.onDark != onDark;
}

/// The pixel at a given normalised distance along the sweep's axis.
Offset _pointAt(_Sweep sweep, Size size, double distance) {
  switch (sweep.axis) {
    case _SweepAxis.up:
      return Offset(0, size.height * (1 - distance));
    case _SweepAxis.down:
      return Offset(0, size.height * distance);
    case _SweepAxis.right:
      return Offset(size.width * distance, 0);
    case _SweepAxis.left:
      return Offset(size.width * (1 - distance), 0);
    case _SweepAxis.radial:
      return sweep.centre;
  }
}
