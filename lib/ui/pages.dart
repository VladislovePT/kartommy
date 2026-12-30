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
import 'track_glow.dart';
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
            // Not Navigator.canPop: that is also true below a dialog.
            if (ModalRoute.of(context)?.isFirst == false) ...[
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
    this.bottom,
    required this.body,
  });

  /// Null leaves the background plain.
  final AppController? app;
  final String title;
  final List<Widget> actions;
  final Widget? floating;

  /// The main button, which stays in sight below the list.
  final Widget? bottom;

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
        if (app case final app?)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            // The keyboard covers it, so that the map does not start over for
            // every step in which the keyboard slides in.
            height: MediaQuery.sizeOf(context).height,
            child: TrackBackdrop(app, dim: 0.55),
          ),
        Builder(
          builder: (context) => body(
            context,
            MediaQuery.paddingOf(context) +
                EdgeInsets.fromLTRB(16, 16, 16, bottom == null ? 16 : 88),
          ),
        ),
        if (bottom case final bottom?)
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.all(16),
              child: SizedBox(width: double.infinity, child: bottom),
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
class TrackBackdrop extends StatelessWidget {
  const TrackBackdrop(
    this.app, {
    super.key,
    this.dim = 0,
    this.covered = EdgeInsets.zero,
    this.layout = false,
  });

  final AppController app;

  /// From 0 for the photo at night to 1 for black.
  final double dim;
  final EdgeInsets covered;

  /// Draws the layout as a glowing line, and the top dark for the logo. Also
  /// adds the button for the map credits.
  final bool layout;

  /// Greys from nearly black to a soft light one, whatever the photo's colours.
  static const _night = ColorFilter.matrix([
    0.185, 0.364, 0.068, 0, -7.75, //
    0.189, 0.371, 0.069, 0, -7.12,
    0.196, 0.386, 0.072, 0, -5.71,
    0, 0, 0, 1, 0,
  ]);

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
    final photo = RepaintBoundary(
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
                  // Else it takes the focus, and with it the keyboard.
                  keyboardOptions: KeyboardOptions.disabled(),
                ),
                maxZoom: 21,
                backgroundColor: Kt.background,
              ),
              children: [
                ColorFiltered(
                  colorFilter: _night,
                  child: MapTiles(imageryZoom: venue?.imageryZoom ?? 18),
                ),
                ColoredBox(
                  color: Colors.black.withValues(alpha: dim),
                  child: const SizedBox.expand(),
                ),
                if (layout) ...[
                  const _Fade(),
                  if (outline.isNotEmpty)
                    TrackGlow(
                      // The light runs the way that is driven.
                      venue!.layouts.skip(1).any((t) => t.id == track.id)
                          ? outline.reversed.toList()
                          : outline,
                      key: ValueKey(track.id),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (!layout) return photo;
    // Behind a list it could not be pressed. The About page has it as well.
    return Stack(
      fit: StackFit.expand,
      children: [
        photo,
        MapCredit(padding: covered.copyWith(top: 0)),
      ],
    );
  }
}

/// Darkens the top, where the logo is.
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
