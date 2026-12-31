import 'outline.dart';
import 'pit_zone.dart';
import 'track.dart';
import 'venues.dart';

/// A track while somebody builds or changes it.
class TrackDraft {
  TrackDraft({required this.id, this.finish});

  /// Of a track with only its lines.
  factory TrackDraft.ofTrack(Track track, {PitZone? pit}) =>
      TrackDraft(id: track.id, finish: track.finish)
        ..name = track.name
        ..sectors = [...track.sectors]
        ..pit = pit;

  /// [layouts] are those of the venue with any lines that the user moved.
  factory TrackDraft.ofVenue(Venue v, {List<Track>? layouts, PitZone? pit}) {
    final tracks = layouts ?? v.layouts;
    final main = mainOf(v), isMain = main.id == v.id;
    return TrackDraft(id: v.id, finish: tracks.first.finish)
      .._base = v
      .._layouts = tracks
      .._main = isMain ? null : main
      .._layoutOf = isMain ? v.layoutOf : main.id
      ..name = isMain ? v.name : layoutName(v)
      ..place = v.place
      ..description = v.description
      ..karts = [...v.karts]
      ..website = _fact(v, 'Website')
      ..sectors = [...tracks.first.sectors]
      ..outline = v.outline
      ..corners = [...v.corners]
      ..pit = pit ?? v.pit
      ..bothWays = tracks.length > 1;
  }

  /// Another layout of the track that [v] belongs to, still without an outline.
  factory TrackDraft.besides(Venue v, String id) =>
      TrackDraft(id: id, finish: v.layouts.first.finish)
        .._beside = v
        .._main = mainOf(v)
        .._layoutOf = mainOf(v).id
        ..place = v.place
        ..karts = [...v.karts]
        ..website = _fact(v, 'Website')
        ..pit = v.pit;

  /// Another layout that starts as a copy of [v]. See [TrackDraft.ofVenue].
  factory TrackDraft.copyOf(
    Venue v,
    String id, {
    List<Track>? layouts,
    PitZone? pit,
  }) {
    final from = TrackDraft.ofVenue(v, layouts: layouts, pit: pit);
    return TrackDraft.besides(v, id)
      ..finish = from.finish
      ..sectors = from.sectors
      ..outline = from.outline
      ..corners = from.corners
      ..pit = from.pit
      ..bothWays = from.bothWays;
  }

  final String id;
  String name = '', place = '', description = '', website = '';
  List<String> karts = [];
  Gate? finish;

  /// In driving order once there is an outline.
  List<Gate> sectors = [];

  /// Empty when there is none.
  Outline outline = const [];
  List<Corner> corners = [];
  PitZone? pit;

  /// Karts also go round the other way.
  bool bothWays = false;

  Venue? _base, _beside;

  /// The track that this is another layout of.
  Venue? _main;
  String? _layoutOf;

  /// Then [name] is only what the layout is called.
  bool get isLayout => _main != null;
  String get _title =>
      isLayout ? '${_main!.name}, ${name.trim()}' : name.trim();
  List<Track> _layouts = const [];

  static String _fact(Venue v, String label) =>
      v.facts.where((f) => f.$1 == label).firstOrNull?.$2 ?? '';

  /// Numbers the corners in the order in which they come.
  void setCorners(Iterable<(double, double)> places) {
    final line = finish == null ? outline : startingAt(outline, finish!);
    final loop = line ?? outline;
    final order = [for (final p in places) (nearestOn(loop, p).$1, p)]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    corners = [
      for (final (i, (_, (lat, lon))) in order.indexed)
        Corner('T${i + 1}', lat, lon),
    ];
  }

  /// What is still wrong with it, for the user.
  String? get problem {
    final finish = this.finish;
    if (finish == null) return 'Place the start/finish line first.';
    if (name.trim().isEmpty) {
      return 'Give the ${isLayout ? 'layout' : 'track'} a name first.';
    }
    if (outline.isEmpty) {
      return isLayout ? 'Draw the outline of this layout first.' : null;
    }
    final loop = startingAt(outline, finish);
    if (loop == null) {
      return 'The start/finish line is not on the outline. Move one of them.';
    }
    for (final (i, s) in sectors.indexed) {
      if (!crosses(loop, s)) {
        return 'Sector line ${i + 1} is not on the outline, or points the '
            'wrong way.';
      }
    }
    return null;
  }

  /// Only the lines. For when there is no [problem].
  Track get track =>
      Track(id: id, name: _title, finish: finish!, sectors: sectors);

  /// The whole track, or null without an outline. For when there is no
  /// [problem].
  Venue? get venue {
    if (outline.isEmpty) return null;
    final base = _base, lines = finish!;
    final sameWay = identical(base?.outline, outline) && _sameLines;
    final loop = sameWay ? outline : startingAt(outline, lines)!;
    int along(Gate g) => nearestOn(loop, (g.latitude, g.longitude)).$1;
    final inOrder = _sameLines
        ? sectors
        : ([...sectors]..sort((a, b) => along(a).compareTo(along(b))));
    final title = _title;
    final made = Venue(
      id: id,
      version: base?.version ?? 1,
      name: title,
      place: place.trim(),
      description: description.trim(),
      facts: const [],
      note: base?.note ?? '',
      outline: loop,
      corners: corners,
      layouts: [
        Track(
          id: _layouts.firstOrNull?.id ?? id,
          name: title,
          finish: lines,
          sectors: inOrder,
        ),
      ],
      imageryZoom: base?.imageryZoom ?? _beside?.imageryZoom ?? 18,
      karts: karts,
      timing: base?.timing ?? _beside?.timing,
      pit: pit,
      layoutOf: _layoutOf,
    );
    return Venue(
      id: made.id,
      version: made.version,
      name: made.name,
      place: made.place,
      description: made.description,
      facts: _facts(made, sameOutline: identical(base?.outline, outline)),
      note: made.note,
      outline: loop,
      corners: made.corners,
      layouts: [
        made.layouts.first,
        if (bothWays) _otherWay(made.layouts.first, made.clockwise),
      ],
      imageryZoom: made.imageryZoom,
      karts: made.karts,
      timing: made.timing,
      pit: made.pit,
      layoutOf: made.layoutOf,
    );
  }

  /// The lines are those that it had at first.
  bool get _sameLines {
    final before = _layouts.firstOrNull;
    return before != null &&
        identical(before.finish, finish) &&
        before.sectors.length == sectors.length &&
        before.sectors.indexed.every((s) => identical(s.$2, sectors[s.$1]));
  }

  Track _otherWay(Track first, bool clockwise) {
    final before = _layouts.elementAtOrNull(1);
    final sameName = before != null && _base!.name == first.name;
    Gate turned(Gate g) => g.copyWith(heading: (g.heading + 180) % 360);
    return Track(
      id: before?.id ?? '$id-reverse',
      name: sameName
          ? before.name
          : '${first.name}, ${clockwise ? 'anticlockwise' : 'clockwise'}',
      finish: before != null && _sameLines
          ? before.finish
          : turned(first.finish),
      sectors: before != null && _sameLines
          ? before.sectors
          : [for (final s in first.sectors.reversed) turned(s)],
    );
  }

  /// Keeps what is known about the place and corrects what was changed here.
  List<(String, String)> _facts(Venue made, {required bool sameOutline}) {
    final base = _base;
    final facts = <String, String>{
      for (final (label, value)
          in base?.facts ?? _beside?.facts ?? const <(String, String)>[])
        // What is only true for the other layout.
        if (base != null ||
            const {'Opened', 'Address', 'Phone'}.contains(label))
          label: value,
    };
    void put(String label, String value) =>
        value.isEmpty ? facts.remove(label) : facts[label] = value;
    if (!sameOutline) {
      put('Length', 'About ${outlineLength(made.outline).round()} m');
      if (base == null || base.clockwise != made.clockwise) {
        put('Usual direction', made.clockwise ? 'Clockwise' : 'Anticlockwise');
      }
    }
    if (base == null || base.corners.length != corners.length) {
      put('Corners', corners.isEmpty ? '' : '${corners.length}');
    }
    if (base == null || base.karts.join() != karts.join()) {
      put('Rental karts', karts.join(', '));
    }
    put('Website', website.trim());
    return [for (final MapEntry(:key, :value) in facts.entries) (key, value)];
  }
}
