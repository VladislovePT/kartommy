import 'package:flutter/foundation.dart';

import '../core/venues.dart';
import '../data/store.dart';
import '../leaderboard/leaderboard.dart';

/// A track that the server offers, in short.
class TrackOffer {
  const TrackOffer({
    required this.id,
    required this.version,
    required this.name,
    required this.place,
    required this.layouts,
    required this.format,
    this.layoutOf,
  });

  final String id, name, place;
  final int version, format;

  /// The ID of the track that this is another layout of.
  final String? layoutOf;

  /// The IDs of its two directions, which sessions and events know it by.
  final List<String> layouts;

  /// Otherwise it needs a newer app.
  bool get readable => format == Venue.format;

  bool matches(String search) {
    final words = plainWords('$name $place');
    return plainWords(search).every((s) => words.any((w) => w.startsWith(s)));
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'version': version,
    'format': format,
    'name': name,
    'place': place,
    'layouts': layouts,
    'layoutOf': ?layoutOf,
  };

  factory TrackOffer.fromJson(Map<String, dynamic> j) => TrackOffer(
    id: j['id'] as String,
    version: j['version'] as int,
    format: j['format'] as int,
    name: j['name'] as String,
    place: j['place'] as String,
    layouts: (j['layouts'] as List).cast<String>().toList(),
    layoutOf: j['layoutOf'] as String?,
  );
}

/// The officially supported tracks: those that the server offers, and those
/// that the user downloaded, which also work without a connection.
class SupportedTracks extends ChangeNotifier {
  SupportedTracks(this.store);

  final Store store;

  List<TrackOffer> _offers = [];

  /// By name, as the server last listed them.
  List<TrackOffer> get offers => _offers;

  /// Every track once, without its other layouts.
  List<TrackOffer> get mainOffers => [
    for (final o in _offers)
      if (mainOffer(o) == o) o,
  ];

  TrackOffer mainOffer(TrackOffer offer) =>
      _offers
          .where((o) => o.id == offer.layoutOf && o.layoutOf == null)
          .firstOrNull ??
      offer;

  /// The other layouts of a track.
  List<TrackOffer> layoutsOf(TrackOffer main) => [
    for (final o in _offers)
      if (o != main && mainOffer(o) == main) o,
  ];

  final Map<String, Venue> _downloaded = {};

  /// Taken off the list by the user, so not to be downloaded by itself.
  final Set<String> _removed = {};

  /// Not the user's own version of it.
  static Venue? _here(String id) =>
      officialVenues.where((v) => v.id == id).firstOrNull;

  /// On the user's track list.
  bool has(TrackOffer offer) => _here(offer.id) != null;

  /// Whether the user took it off their list.
  bool wasRemoved(TrackOffer offer) => _removed.contains(offer.id);

  /// Tracks that come with the app always stay.
  bool canRemove(Venue venue) =>
      _downloaded.containsKey(venue.id) &&
      !includedVenues.any((v) => v.id == venue.id);

  Future<void> load() async {
    _offers = [];
    _downloaded.clear();
    _removed.clear();
    try {
      final json = await store.loadSupported();
      for (final t in json['downloaded'] as List? ?? const []) {
        try {
          final venue = Venue.fromJson(t as Map<String, dynamic>);
          _downloaded[venue.id] = venue;
        } catch (e) {
          debugPrint('Skipped a downloaded track: $e');
        }
      }
      _removed.addAll((json['removed'] as List? ?? const []).cast());
      _offers = _parse(json['offers']);
    } catch (e) {
      // Can be downloaded again.
      debugPrint('Could not read the downloaded tracks: $e');
    }
    _use();
  }

  static List<TrackOffer> _parse(Object? json) {
    final offers = <TrackOffer>[];
    for (final t in json as List? ?? const []) {
      try {
        final offer = TrackOffer.fromJson(t as Map<String, dynamic>);
        if (Store.safeId.hasMatch(offer.id)) offers.add(offer);
      } catch (e) {
        // From a newer server, perhaps.
        debugPrint('Skipped a supported track: $e');
      }
    }
    String key(TrackOffer o) => plainWords(o.name).join(' ');
    return offers..sort((a, b) => key(a).compareTo(key(b)));
  }

  /// Takes over the server's list.
  Future<void> update(Map<String, dynamic> json) {
    _offers = _parse(json['tracks'] as List);
    return _save();
  }

  /// What to fetch without being asked: newer versions of the tracks on this
  /// phone, their other layouts, and those that are [needed].
  List<TrackOffer> due(Set<String> needed) => [
    for (final o in _offers)
      if (o.readable)
        if (_here(o.id) case final here?) ...[
          if (o.version > here.version) o,
        ] else if (!_removed.contains(o.id) &&
            (o.layouts.any(needed.contains) || _here(mainOffer(o).id) != null))
          o,
  ];

  /// Throws for something that is not the track [id].
  Future<void> keep(String id, Map<String, dynamic> json) {
    final venue = Venue.fromJson(json);
    if (venue.id != id) throw const FormatException('Another track');
    _downloaded[id] = venue;
    _removed.remove(id);
    _use();
    return _save();
  }

  Future<void> remove(Venue venue) {
    _downloaded.remove(venue.id);
    _removed.add(venue.id);
    _use();
    return _save();
  }

  void _use() {
    useDownloadedVenues(_downloaded.values);
    notifyListeners();
  }

  Future<void> _save() {
    notifyListeners();
    return store.saveSupported({
      'offers': [for (final o in _offers) o.toJson()],
      'downloaded': [for (final v in _downloaded.values) v.toJson()],
      'removed': _removed.toList(),
    });
  }
}
