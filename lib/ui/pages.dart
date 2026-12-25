import 'dart:ui' as ui;

import 'dart:async';
import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/track.dart';
import '../core/venues.dart';
import 'glass.dart';
import 'theme.dart';
import 'track_map.dart';

/// The row at the top of a page: back, a title or a choice, and buttons.
class TopBar extends StatelessWidget implements PreferredSizeWidget {
  const TopBar({
    super.key,
    this.title = '',
    this.middle,
    this.actions = const [],
  });

  final String title;
  final Widget? middle;
  final List<Widget> actions;

  static const height = 64.0;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            if (Navigator.canPop(context)) ...[
              GlassIconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
                icon: Icons.arrow_back_ios_new_rounded,
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child:
                  middle ??
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      shadows: const [
                        Shadow(blurRadius: 8),
                        Shadow(blurRadius: 3),
                      ],
                    ),
                  ),
            ),
            for (final a in actions) ...[const SizedBox(width: 10), a],
          ],
        ),
      ),
    ),
  );
}

/// A page with a list, on the darkened photo of the track.
class ListPage extends StatelessWidget {
  const ListPage({
    super.key,
    this.app,
    required this.title,
    this.actions = const [],
    this.floating,
    required this.body,
  });

  /// Null leaves the background plain.
  final AppController? app;
  final String title;
  final List<Widget> actions;
  final Widget? floating;

  /// Has to use the padding it is given, so that the list scrolls below the
  /// bar.
  final Widget Function(BuildContext context, EdgeInsets padding) body;

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: TopBar(title: title, actions: actions),
    floatingActionButton: floating,
    body: Stack(
      fit: StackFit.expand,
      children: [
        if (app case final app?) TrackBackdrop(app, dim: 0.72),
        Builder(
          builder: (context) => body(
            context,
            MediaQuery.paddingOf(context) + const EdgeInsets.all(16),
          ),
        ),
        const Align(alignment: Alignment.topCenter, child: TopShade()),
      ],
    ),
  );
}

/// Keeps the title readable while a list scrolls below it.
class TopShade extends StatelessWidget {
  const TopShade({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      height: MediaQuery.paddingOf(context).top + 8,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.6, 1],
          colors: [Color(0xE6070A0D), Color(0x00070A0D)],
        ),
      ),
    ),
  );
}

/// A map that fills the screen, with a glass pane that can be pulled up over
/// it. Sideways the pane is on the right.
class MapPage extends StatefulWidget {
  const MapPage({
    super.key,
    required this.bar,
    required this.map,
    required this.children,
    this.open = 0.44,
  });

  final TopBar bar;

  /// Gets the parts of the screen that the bar and the pane cover.
  final Widget Function(BuildContext context, EdgeInsets covered) map;

  /// The contents of the pane.
  final List<Widget> children;

  /// How much of an upright screen the pane takes at first.
  final double open;

  @override
  State<MapPage> createState() => MapPageState();
}

class MapPageState extends State<MapPage> {
  static const _gap = 12.0;

  final _sheet = DraggableScrollableController();
  final _side = ScrollController();

  /// The scrolling of the pane while the phone is upright.
  ScrollController? _pane;
  double _first = 0;

  @override
  void dispose() {
    _sheet.dispose();
    _side.dispose();
    super.dispose();
  }

  /// Lowers the pane again after a choice that shows something on the map.
  void showMap() =>
      // After the tap and the rebuild that follows it: both settle the sheet,
      // which would stop the scrolling.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => scheduleMicrotask(_showMap),
      );

  void _showMap() {
    if (!mounted) return;
    const time = Duration(milliseconds: 280), curve = Curves.easeOutCubic;
    // First, because it stops any scrolling.
    if (_sheet.isAttached && _sheet.size > _first + 0.001) {
      _sheet.animateTo(_first, duration: time, curve: curve);
    }
    for (final scroll in [_side, ?_pane]) {
      if (scroll.hasClients && scroll.offset > 0) {
        scroll.animateTo(0, duration: time, curve: curve);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // The keyboard of a page above must not squeeze this one.
    resizeToAvoidBottomInset: false,
    body: LayoutBuilder(
      builder: (context, room) {
        final safe = MediaQuery.paddingOf(context);
        final size = room.biggest;
        final top = safe.top + TopBar.height;
        final upright = size.height >= size.width;
        final side = min(size.width * 0.48, 420.0);
        final covered = upright
            ? EdgeInsets.only(top: top, bottom: size.height * widget.open)
            : EdgeInsets.only(
                top: top,
                left: safe.left,
                right: side + _gap + safe.right,
              );
        _first = _share(size.height, top, safe, widget.open);
        Widget pane(ScrollController scroll) => Glass.pane(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              children: [
                if (!upright) const SizedBox(height: 16) else const _Handle(),
                ...widget.children,
              ],
            ),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            widget.map(context, covered),
            if (widget.bar.title.isNotEmpty)
              const Align(alignment: Alignment.topCenter, child: TopShade()),
            if (upright)
              Positioned(
                left: _gap,
                right: _gap,
                top: top,
                bottom: max(_gap, safe.bottom),
                child: DraggableScrollableSheet(
                  // Of the room below the bar.
                  controller: _sheet,
                  initialChildSize: _first,
                  minChildSize: _share(size.height, top, safe, 0.2),
                  snap: true,
                  snapSizes: [_first],
                  builder: (_, scroll) => pane(_pane = scroll),
                ),
              )
            else
              Positioned(
                top: safe.top + _gap,
                right: safe.right + _gap,
                bottom: max(_gap, safe.bottom),
                width: side,
                child: pane(_side),
              ),
            Positioned(
              left: upright ? 0 : safe.left,
              right: upright ? 0 : side + _gap + safe.right,
              top: 0,
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                removeRight: true,
                child: widget.bar,
              ),
            ),
          ],
        );
      },
    ),
  );

  static double _share(double height, double top, EdgeInsets safe, double of) {
    final bottom = max(_gap, safe.bottom);
    return ((height * of - bottom) / (height - top - bottom)).clamp(0.1, 0.95);
  }
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.only(top: 8, bottom: 10),
      width: 40,
      height: 4,
      decoration: const ShapeDecoration(
        shape: StadiumBorder(),
        color: Color(0x73FFFFFF),
      ),
    ),
  );
}

/// The satellite photo of the chosen track, only to look at.
HomeLook look = HomeLook.photo;

/// Grey levels from the photo, spread between two colours. [low] and [high]
/// are the levels that become fully dark and fully light.
List<double> _duotone(Color dark, Color bright, double low, double high) {
  final k = 1 / (high - low);
  List<double> row(double d, double b) => [
    0.3 * k * (b - d),
    0.59 * k * (b - d),
    0.11 * k * (b - d),
    0,
    255 * (d - low * k * (b - d)),
  ];
  return [
    ...row(dark.r, bright.r),
    ...row(dark.g, bright.g),
    ...row(dark.b, bright.b),
    0, 0, 0, 1, 0, //
  ];
}

enum HomeLook {
  photo,
  night,
  red,
  ink,
  dusk,
  flood;

  static const _red = Color(0xFFF0302E), _cream = Color(0xFFF8EDE2);

  List<double>? get matrix => switch (this) {
    night => _duotone(
      const Color(0xFF08090B),
      const Color(0xFF8E9299),
      0.1,
      0.95,
    ),
    red => _duotone(const Color(0xFF0C0607), const Color(0xFFA31C21), 0.16, 1.05),
    ink => _duotone(const Color(0xFF0B0B0C), const Color(0xFFCFC4B8), 0.36, 0.72),
    dusk => _duotone(const Color(0xFF0A0F1C), const Color(0xFF8FA6D6), 0.08, 1),
    _ => null,
  };
  bool get light => this == flood;
  double get dim => 0;
  Color? get line => switch (this) {
    photo => null,
    red => _cream,
    _ => _red,
  };
}

class _Fade extends StatelessWidget {
  const _Fade();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xE60A0B0D), Color(0xB30A0B0D), Color(0x000A0B0D)],
        stops: [0, 0.07, 0.2],
      ),
    ),
    child: SizedBox.expand(),
  );
}

/// Darkness with the track lit up in it.
class _Light extends StatelessWidget {
  const _Light(this.outline);

  final List<LatLng> outline;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return CustomPaint(
      size: Size.infinite,
      painter: _LightPainter([
        for (final p in outline) camera.latLngToScreenOffset(p),
      ]),
    );
  }
}

class _LightPainter extends CustomPainter {
  _LightPainter(this.points);

  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    final path = ui.Path()..addPolygon(points, true);
    Paint stroke(double width, double blur, double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..blendMode = BlendMode.dstOut
      ..color = Colors.black.withValues(alpha: alpha)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    canvas
      ..saveLayer(Offset.zero & size, Paint())
      ..drawColor(const Color(0xF0070809), BlendMode.src)
      ..drawPath(path, stroke(46, 16, 0.6))
      ..drawPath(path, stroke(20, 6, 0.75))
      ..restore();
  }

  @override
  bool shouldRepaint(_LightPainter old) => false;
}

class TrackBackdrop extends StatelessWidget {
  const TrackBackdrop(
    this.app, {
    super.key,
    this.dim = 0.2,
    this.covered = EdgeInsets.zero,
    this.line,
  });

  final AppController app;

  /// From 0 for the plain photo to 1 for black.
  final double dim;
  final EdgeInsets covered;

  /// Draws the layout in this colour.
  final Color? line;

  /// The chosen track, else the one driven last, else one that comes with the
  /// app.
  Track get _track =>
      app.selectedTrack ??
      app.sessions.map((s) => s.track).nonNulls.firstOrNull ??
      batalha.layouts.first;

  @override
  Widget build(BuildContext context) {
    final track = _track, finish = track.finish;
    final venue = venueAt(finish.latitude, finish.longitude);
    final outline = [
      for (final (lat, lon) in venue?.outline ?? const <(double, double)>[])
        LatLng(lat, lon),
    ];
    return RepaintBoundary(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, room) => FlutterMap(
              // Starts over for another track or when the phone is turned.
              key: ValueKey((track.id, room.biggest)),
              options: MapOptions(
                initialCenter: LatLng(finish.latitude, finish.longitude),
                initialZoom: 17.5,
                initialRotation: TrackMap.rotationFor(outline, room),
                initialCameraFit: outline.isEmpty
                    ? null
                    : CameraFit.coordinates(
                        coordinates: outline,
                        padding: TrackMap.padding(covered),
                        maxZoom: 19,
                      ),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
                maxZoom: 21,
                backgroundColor: Kt.background,
              ),
              children: [
                if (look.matrix case final matrix?)
                  ColorFiltered(
                    colorFilter: ColorFilter.matrix(matrix),
                    child: MapTiles(imageryZoom: venue?.imageryZoom ?? 18),
                  )
                else
                  MapTiles(imageryZoom: venue?.imageryZoom ?? 18),
                if (look.light && outline.isNotEmpty)
                  _Light(outline)
                else
                  ColoredBox(
                    color: Colors.black.withValues(
                      alpha: look == HomeLook.photo ? dim : look.dim,
                    ),
                    child: const SizedBox.expand(),
                  ),
                if (look != HomeLook.photo) const _Fade(),
                if (line case final line? when outline.isNotEmpty) ...[
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [...outline, outline.first],
                        color: look.line ?? line,
                        strokeWidth: 4,
                        borderColor: Colors.black54,
                        borderStrokeWidth: 1.5,
                      ),
                    ],
                  ),
                ],
                MapCredit(padding: covered.copyWith(top: 0)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
