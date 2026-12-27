/// The dashboards of live timing: the track close up, the plain ones with only
/// figures, and those with a picture beside them. White, colour and lcd are
/// bright, for use in the sun.
enum LiveStyle {
  map,
  numbers,
  lights,
  white,
  colour,
  dial,
  painted,
  arcade,
  tower,
  grip,
  tommy,
  lcd,
}

/// The dashboards that the user picked for live timing, in their order. There is
/// always at least one, and each is in it once.
class Dashboards {
  const Dashboards([
    this.picked = const [
      LiveStyle.map,
      LiveStyle.numbers,
      LiveStyle.lights,
      LiveStyle.white,
      LiveStyle.colour,
    ],
  ]);

  /// Reads what [toJson] wrote, without the names that this version does not
  /// know.
  factory Dashboards.fromJson(Object? json) {
    final picked = {
      if (json is List)
        for (final name in json) ?LiveStyle.values.asNameMap()[name],
    };
    return picked.isEmpty ? const Dashboards() : Dashboards(picked.toList());
  }

  final List<LiveStyle> picked;

  /// All that can still be added.
  List<LiveStyle> get others => [
    for (final s in LiveStyle.values)
      if (!picked.contains(s)) s,
  ];

  /// The one after [style], or the first when [style] is not picked.
  LiveStyle after(LiveStyle style) =>
      picked[(picked.indexOf(style) + 1) % picked.length];

  /// [to] counts without the one that moves.
  Dashboards move(int from, int to) {
    final order = [...picked];
    order.insert(to, order.removeAt(from));
    return Dashboards(order);
  }

  Dashboards add(LiveStyle style) =>
      picked.contains(style) ? this : Dashboards([...picked, style]);

  /// The last one stays.
  Dashboards remove(LiveStyle style) {
    final rest = [
      for (final s in picked)
        if (s != style) s,
    ];
    return rest.isEmpty ? this : Dashboards(rest);
  }

  List<String> toJson() => [for (final s in picked) s.name];
}
