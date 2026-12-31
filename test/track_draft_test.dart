import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/outline.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/track_draft.dart';
import 'package:kartommy/core/venues.dart';

/// The most that [a] is away from [b], in metres.
double away(Outline a, Outline b) {
  final fine = [
    for (var i = 0; i < b.length; i++)
      for (var k = 0; k < 10; k++)
        (
          b[i].$1 + (b[(i + 1) % b.length].$1 - b[i].$1) * k / 10,
          b[i].$2 + (b[(i + 1) % b.length].$2 - b[i].$2) * k / 10,
        ),
  ];
  return a.map((p) => nearestOn(fine, p).$2).reduce((x, y) => x > y ? x : y);
}

void main() {
  List<Sample> drive(Outline outline, {double noise = 0.3}) {
    final sim = RaceSimulator(outline, laps: 3, noiseMetres: noise);
    return [for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25)];
  }

  test('a lap gives the outline', () {
    for (final venue in includedVenues) {
      final samples = drive(venue.outline);
      final track = venue.layouts.first;
      final lap = LapTimer.replay(track, samples).best!;
      final outline = outlineOfLap(samples, lap)!;
      expect(away(outline, venue.outline), lessThan(3), reason: venue.id);
      expect(
        outlineLength(outline),
        closeTo(outlineLength(venue.outline), 25),
        reason: venue.id,
      );
      expect(startingAt(outline, track.finish), isNotNull);
    }
  });

  test('a few points by hand give a round outline', () {
    final corners = [
      for (var i = 0; i < batalha.outline.length; i += 3) batalha.outline[i],
    ];
    final drawn = drawnOutline(corners);
    expect(away(drawn, batalha.outline), lessThan(5));
    expect(away(batalha.outline, drawn), lessThan(5));
    expect(outlineLength(drawn), closeTo(outlineLength(batalha.outline), 25));
  });

  test('pulling moves only what is near', () {
    final from = batalha.outline[40];
    final (lat, lon) = fromMetres(6, 6, from.$1, from.$2);
    final next = pulled(batalha.outline, (lat, lon))!;
    expect(nearestOn(next, (lat, lon)).$2, lessThan(3));
    final far = [
      for (final p in batalha.outline)
        if (toMetres(p.$1, p.$2, from.$1, from.$2).magnitude > 45) p,
    ];
    expect(away(far, next), lessThan(0.3));
    expect(pulled(batalha.outline, (39.7, -8.8)), isNull);
  });

  test('the outline begins at the start line and goes its way', () {
    final finish = batalha.layouts.first.finish;
    final odd = [
      ...batalha.outline.skip(60),
      ...batalha.outline.take(60),
    ].reversed.toList();
    final right = startingAt(odd, finish)!;
    final (lat, lon) = right.first;
    expect(
      toMetres(lat, lon, finish.latitude, finish.longitude).magnitude,
      lessThan(7),
    );
    expect(
      (headingOn(right, 3) - finish.heading + 180) % 360 - 180,
      closeTo(0, 40),
    );
    expect(away(right, batalha.outline), lessThan(0.5));
    expect(startingAt(leiria.outline, finish), isNull);
  });

  test('finds about as many corners as a person', () {
    for (final v in includedVenues) {
      final found = findCorners(v.outline);
      expect(found.length, closeTo(v.corners.length, 3), reason: v.id);
    }
  });

  test('a supported track that nobody changed stays the same', () {
    for (final v in includedVenues) {
      final draft = TrackDraft.ofVenue(v);
      expect(draft.problem, isNull);
      expect(jsonEncode(draft.venue!.toJson()), jsonEncode(v.toJson()));
    }
  });

  test('a new track has its facts, both directions and is saved whole', () {
    final samples = drive(leiria.outline);
    final lines = leiria.layouts.first;
    final draft = TrackDraft(id: '123', finish: lines.finish);
    expect(draft.problem, contains('name'));
    draft.name = ' Évora ';
    expect(draft.problem, isNull);
    expect(draft.venue, isNull);
    draft
      ..outline = outlineOfLap(samples, LapTimer.replay(lines, samples).best!)!
      // In the wrong order.
      ..sectors = [...lines.sectors.reversed]
      ..place = 'Évora, Portugal'
      ..karts = ['270 cc', '390 cc']
      ..bothWays = true
      ..setCorners([
        for (final c in leiria.corners.reversed) (c.latitude, c.longitude),
      ]);
    expect(draft.problem, isNull);
    final venue = draft.venue!;
    expect(venue.name, 'Évora');
    expect(venue.layouts.map((t) => t.id), ['123', '123-reverse']);
    expect(venue.layouts.last.name, 'Évora, anticlockwise');
    expect(venue.layouts.first.sectors, lines.sectors);
    expect(venue.corners.map((c) => (c.name, c.latitude)), [
      for (final c in leiria.corners) (c.name, c.latitude),
    ]);
    expect(
      venue.facts,
      containsAll([
        ('Usual direction', 'Clockwise'),
        ('Corners', '13'),
        ('Rental karts', '270 cc, 390 cc'),
      ]),
    );
    // The other direction counts laps too.
    final back = LapTimer.replay(
      venue.layouts.last,
      drive([venue.outline.first, ...venue.outline.skip(1).toList().reversed]),
    );
    expect(back.laps, hasLength(3));
    expect(back.laps.first.sectorsUs, everyElement(isNotNull));

    final saved = SavedTrack.of(venue);
    final json = jsonDecode(jsonEncode(saved.toJson())) as Map<String, dynamic>;
    expect(
      jsonEncode(SavedTrack.fromJson(json).toJson()),
      jsonEncode(saved.toJson()),
    );
    // An older app reads the lines, and one that knows less than this one too.
    expect(Track.fromJson(json).name, 'Évora');
    (json['venue'] as Map)['format'] = 99;
    expect(SavedTrack.fromJson(json).venue, isNull);
    expect(SavedTrack.fromJson(json).track.finish.width, lines.finish.width);
  });

  test('says which line is not on the outline', () {
    final draft = TrackDraft.ofVenue(batalha);
    draft.sectors[1] = leiria.layouts.first.sectors.first;
    expect(draft.problem, startsWith('Sector line 2'));
    draft.finish = leiria.layouts.first.finish;
    expect(draft.problem, startsWith('The start/finish line'));
  });

  test('another layout keeps the place, not the shape', () {
    final draft = TrackDraft.besides(batalha, '9')..name = 'Batalha, short';
    expect(draft.outline, isEmpty);
    draft.outline = drawnOutline([
      for (var i = 0; i < batalha.outline.length; i += 5) batalha.outline[i],
    ]);
    final venue = draft.venue!;
    expect(venue.timing!.address, batalha.timing!.address);
    expect(venue.pit, batalha.pit);
    expect(venue.facts.map((f) => f.$1), isNot(contains('Width')));
    expect(venue.facts, contains(('Opened', '1993')));

    useOwnVenues([venue]);
    addTearDown(() => useOwnVenues(const []));
    expect(venueOf(venue.layouts.first), same(venue));
    expect(venueOf(batalha.layouts.last), same(batalha));
  });
}
