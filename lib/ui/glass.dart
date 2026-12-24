import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Whether glass blurs and bends what is behind it. That has to be worked out
/// again for every frame, so it is off unless the user wants it.
class GlassScope extends InheritedWidget {
  const GlassScope({super.key, required this.full, required super.child});

  final bool full;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>()?.full ?? false;

  @override
  bool updateShouldNotify(GlassScope old) => old.full != full;
}

/// A see-through pane with a bright edge. For controls that float above a map;
/// put plain cards on top of it, not more glass.
class Glass extends StatelessWidget {
  /// Clear glass, for buttons.
  const Glass({
    super.key,
    this.radius = 28,
    this.blur = 2,
    this.tint = const Color(0x5C181E26),
    this.plain = const Color(0xB3181E26),
    this.bevel = 15,
    this.bend = 26,
    required this.child,
  });

  /// Darker and more blurred, to read text on.
  const Glass.pane({super.key, this.radius = 32, required this.child})
    : blur = 10,
      tint = const Color(0x99121820),
      plain = const Color(0xD9121820),
      bevel = 22,
      bend = 44;

  /// A magnifying glass: nothing is blurred or tinted.
  const Glass.lens({super.key, required this.radius, required this.child})
    : blur = 0,
      tint = const Color(0x00000000),
      plain = const Color(0x00000000),
      bevel = 40,
      bend = 44;

  final double radius, blur, bevel, bend;

  /// [tint] is for the full effect. [plain] is darker, because nothing is
  /// blurred then.
  final Color tint, plain;
  final Widget child;

  static ui.FragmentProgram? _program;

  /// Whether this phone can show the full effect.
  static bool get canBend => _program != null;

  /// Call once before the first frame. Phones that cannot bend the picture get
  /// the blur alone.
  static Future<void> load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/glass.frag');
    } catch (e) {
      debugPrint('No glass shader: $e');
    }
  }

  @override
  Widget build(BuildContext context) =>
      GlassScope.of(context) ? _full(context) : _plain();

  Widget _plain() => CustomPaint(
    painter: _Pane(radius, plain),
    foregroundPainter: _Rim(radius, soft: false),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Material(type: MaterialType.transparency, child: child),
    ),
  );

  Widget _full(BuildContext context) => CustomPaint(
    painter: _Shadow(radius),
    child: _GlassFilter(
      glass: this,
      program: _program,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
      route: ModalRoute.of(context),
      group: BackdropGroup.of(context)?.backdropKey,
      child: CustomPaint(
        painter: _Tint(tint),
        foregroundPainter: _Rim(radius),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    ),
  );
}

class _GlassFilter extends SingleChildRenderObjectWidget {
  const _GlassFilter({
    required this.glass,
    required this.program,
    required this.pixelRatio,
    required this.route,
    required this.group,
    required super.child,
  });

  final Glass glass;
  final ui.FragmentProgram? program;
  final double pixelRatio;
  final ModalRoute<Object?>? route;
  final BackdropKey? group;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlass(this);

  @override
  void updateRenderObject(BuildContext context, _RenderGlass renderObject) =>
      renderObject.widget = this;
}

class _RenderGlass extends RenderProxyBox {
  _RenderGlass(this._widget);

  _GlassFilter _widget;
  set widget(_GlassFilter value) {
    final old = _widget;
    _widget = value;
    if (attached && !identical(old.route, value.route)) {
      _listen(old, false);
      _listen(value, true);
    }
    markNeedsPaint();
  }

  // Kept until the pane moves or changes.
  ui.FragmentShader? _shader;
  ui.ImageFilter? _bend;
  List<double> _values = const [];
  final _clip = LayerHandle<ClipRRectLayer>();

  /// While the page slides in or out, the pane is not where it is painted, so
  /// the bending waits until the page is still.
  bool get _still {
    final r = _widget.route;
    return (r?.animation?.isCompleted ?? true) &&
        (r?.secondaryAnimation?.isDismissed ?? true);
  }

  void _moved(AnimationStatus _) => markNeedsPaint();

  void _listen(_GlassFilter w, bool on) {
    for (final a in [w.route?.animation, w.route?.secondaryAnimation]) {
      on ? a?.addStatusListener(_moved) : a?.removeStatusListener(_moved);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen(_widget, true);
  }

  @override
  void detach() {
    _listen(_widget, false);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  ui.ImageFilter? _filter() {
    final g = _widget.glass;
    final blur = g.blur == 0
        ? null
        : ui.ImageFilter.blur(
            sigmaX: g.blur,
            sigmaY: g.blur,
            tileMode: TileMode.mirror,
          );
    final program = _widget.program;
    if (program == null || !_still) return blur;
    final pane = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    final values = [
      for (final v in [
        pane.left,
        pane.top,
        pane.width,
        pane.height,
        g.radius.clamp(0.0, size.shortestSide / 2),
        g.bevel.clamp(0.0, size.shortestSide / 2),
        g.bend,
      ])
        v * _widget.pixelRatio,
      g.blur > 5 ? 1.6 : 1.25,
    ];
    if (_bend case final bend? when listEquals(values, _values)) return bend;
    _values = values;
    _shader?.dispose();
    final shader = _shader = program.fragmentShader();
    // The engine fills in the first two numbers.
    for (final (i, v) in values.indexed) {
      shader.setFloat(i + 2, v);
    }
    final bend = ui.ImageFilter.shader(shader);
    return _bend = blur == null
        ? bend
        : ui.ImageFilter.compose(outer: bend, inner: blur);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final box = Offset.zero & size;
    final filter = _filter();
    _clip.layer = context.pushClipRRect(
      needsCompositing,
      offset,
      box,
      RRect.fromRectAndRadius(box, Radius.circular(_widget.glass.radius)),
      (context, offset) {
        if (filter == null) return super.paint(context, offset);
        final l = (layer as BackdropFilterLayer?) ?? BackdropFilterLayer();
        l
          ..filter = filter
          ..backdropKey = _widget.group;
        context.pushLayer(l, super.paint, offset);
        layer = l;
      },
      oldLayer: _clip.layer,
    );
  }

  @override
  void dispose() {
    _clip.layer = null;
    _shader?.dispose();
    super.dispose();
  }
}

class _Shadow extends CustomPainter {
  const _Shadow(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final pane = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    // Only around the pane, because the glass would show it otherwise.
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(60))
          ..addRRect(pane),
      )
      ..drawRRect(
        pane.shift(const Offset(0, 8)),
        Paint()
          ..color = const Color(0x59000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Shadow old) => old.radius != radius;
}

/// The pane without the full effect: a shadow, the tint and some light from
/// above.
class _Pane extends CustomPainter {
  const _Pane(this.radius, this.color);

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0) return;
    final box = Offset.zero & size;
    final pane = RRect.fromRectAndRadius(box, Radius.circular(radius));
    canvas
      ..drawRRect(
        pane.shift(const Offset(0, 5)),
        Paint()
          ..color = const Color(0x40000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      )
      ..drawRRect(
        pane,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.alphaBlend(const Color(0x1FFFFFFF), color), color],
            stops: const [0, 0.5],
          ).createShader(box),
      );
  }

  @override
  bool shouldRepaint(_Pane old) => old.radius != radius || old.color != color;
}

class _Tint extends CustomPainter {
  const _Tint(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawColor(color, .srcOver);

  @override
  bool shouldRepaint(_Tint old) => old.color != color;
}

/// The light caught by the edge: bright at the top, weaker at the bottom.
class _Rim extends CustomPainter {
  const _Rim(this.radius, {this.soft = true});

  final double radius;

  /// Adds a glow inside the edge.
  final bool soft;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    RRect edge(double inset) => RRect.fromRectAndRadius(
      box.deflate(inset),
      Radius.circular(
        (radius.clamp(0, size.shortestSide / 2) - inset).clamp(0, 999),
      ),
    );
    Paint light(double strength, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = LinearGradient(
        begin: const Alignment(-0.5, -1),
        end: const Alignment(0.5, 1),
        colors: [
          for (final a in const [0.95, 0.22, 0.14, 0.6])
            Colors.white.withValues(alpha: a * strength),
        ],
        stops: const [0, 0.35, 0.7, 1],
      ).createShader(box);
    if (soft) {
      canvas.drawRRect(
        edge(3),
        light(0.22, 5)..maskFilter = const MaskFilter.blur(.normal, 2),
      );
    }
    canvas.drawRRect(edge(0.7), light(soft ? 0.85 : 0.6, 1.4));
  }

  @override
  bool shouldRepaint(_Rim old) => old.radius != radius || old.soft != soft;
}

/// A round button on glass.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 24,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(48),
        backgroundColor: selected ? Kt.slow : null,
        foregroundColor: selected ? Colors.black : Kt.text,
      ),
      icon: Icon(icon),
    ),
  );
}

/// The round button for menus on glass.
class GlassMenu<T> extends StatelessWidget {
  const GlassMenu({
    super.key,
    required this.items,
    this.icon = Icons.more_horiz,
    this.tooltip,
    this.value,
    this.onSelected,
  });

  final PopupMenuItemBuilder<T> items;
  final IconData icon;
  final String? tooltip;
  final T? value;
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 24,
    child: SizedBox.square(
      dimension: 48,
      child: PopupMenuButton<T>(
        icon: Icon(icon, color: Kt.text),
        tooltip: tooltip,
        initialValue: value,
        onSelected: onSelected,
        itemBuilder: items,
      ),
    ),
  );
}

/// A choice between a few views.
class GlassTabs<T> extends StatelessWidget {
  const GlassTabs({
    super.key,
    required this.values,
    required this.selected,
    required this.onChanged,
  });

  final Map<T, String> values;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 24,
    child: SizedBox(height: 48, child: Tabs(values, selected, onChanged)),
  );
}

/// The choice itself, for use on a pane that is already glass.
class Tabs<T> extends StatelessWidget {
  const Tabs(this.values, this.selected, this.onChanged, {super.key});

  final Map<T, String> values;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final MapEntry(key: value, value: label) in values.entries)
        Expanded(
          child: Semantics(
            button: true,
            selected: value == selected,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => onChanged(value),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: value == selected
                        ? Kt.slow
                        : Kt.slow.withValues(alpha: 0),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: value == selected ? Colors.black : Kt.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
