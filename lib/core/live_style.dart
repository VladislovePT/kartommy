/// The dashboards of live timing: the track close up, or one of the plain ones
/// without a map. White and colour are bright, for use in the sun.
enum LiveStyle { map, numbers, lights, white, colour }

/// The dashboards in the user's order, and which of them a double tap in live
/// timing goes through. That is always at least one.
class Dashboards {
  const Dashboards() : all = LiveStyle.values, _off = const {};

  const Dashboards._(this.all, this._off);

  /// Reads what [toJson] wrote. Dashboards that it does not name, such as those
  /// of a newer version, come last and are on.
  factory Dashboards.fromJson(Object? json) {
    if (json is! Map) return const Dashboards();
    Iterable<LiveStyle> named(Object? names) => [
      if (names is List)
        for (final name in names) ?LiveStyle.values.asNameMap()[name],
    ];
    final off = named(json['off']).toSet();
    return Dashboards._(
      {...named(json['order']), ...LiveStyle.values}.toList(),
      off.length < LiveStyle.values.length ? off : const {},
    );
  }

  final List<LiveStyle> all;
  final Set<LiveStyle> _off;

  bool isOn(LiveStyle style) => !_off.contains(style);

  List<LiveStyle> get on => all.where(isOn).toList();

  /// The one after [style], or the first when [style] is off.
  LiveStyle after(LiveStyle style) {
    final on = this.on;
    return on[(on.indexOf(style) + 1) % on.length];
  }

  /// [to] counts without the one that moves.
  Dashboards move(int from, int to) {
    final order = [...all];
    order.insert(to, order.removeAt(from));
    return Dashboards._(order, _off);
  }

  /// The last one that is on stays on.
  Dashboards turn(LiveStyle style, {required bool on}) {
    final off = on ? ({..._off}..remove(style)) : {..._off, style};
    return off.length < all.length ? Dashboards._(all, off) : this;
  }

  Map<String, dynamic> toJson() => {
    'order': [for (final s in all) s.name],
    'off': [for (final s in _off) s.name],
  };
}
