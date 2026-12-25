import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/cut.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../data/store.dart';
import '../sync/transfers.dart';
import 'pages.dart';
import 'profile_screen.dart';
import 'theme.dart';
import 'track_map.dart';

/// Hands a session, or the part that a friend drove, to that friend. Pops with
/// their name once it is offered.
class TransferScreen extends StatefulWidget {
  const TransferScreen(
    this.app,
    this.session, {
    super.key,
    required this.samples,
    required this.timer,
  });

  final AppController app;
  final SessionInfo session;
  final List<Sample> samples;
  final LapTimer? timer;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  /// Shorter is not a stint.
  static const _shortest = 10 * 1000000;

  late final List<Sample> _positions = [
    for (final s in widget.samples)
      if (s.usable) s,
  ];
  late final int _start = _positions.firstOrNull?.timeUs ?? 0;
  late final int _end = _positions.lastOrNull?.timeUs ?? 0;

  /// The start and end of the session, and everything between where it can be
  /// cut.
  late final List<CutPoint> _points = [
    CutPoint(_start),
    for (final p in cutPoints(widget.samples, widget.timer))
      if (p.timeUs - _start > minPartUs && _end - p.timeUs > minPartUs) p,
    CutPoint(_end),
  ];
  int _from = 0;
  late int _to = _points.length - 1;

  Person? _friend;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    final people = widget.app.sync!.friends.people;
    if (people.length == 1) {
      _friend = (id: people.single.id, name: people.single.name);
    }
    // Drivers change while the kart stands still, so the first guess is the
    // time between two stops that nobody else was offered yet.
    final stops = [
      for (final (i, p) in _points.indexed)
        if (p.stopUs != null) i,
    ];
    final marks = [...stops, _points.length - 1, 0];
    for (var i = 0; i < marks.length; i++) {
      final from = i == marks.length - 1 ? 0 : marks[i];
      final to = i == marks.length - 1
          ? stops.firstOrNull ?? _points.length - 1
          : marks[i + 1];
      if (to <= from) continue;
      _from = from;
      _to = to;
      if (_taken == null) return;
    }
  }

  int? get _fromUs => _from == 0 ? null : _points[_from].timeUs;
  int? get _toUs => _to == _points.length - 1 ? null : _points[_to].timeUs;

  Transfer? get _taken =>
      widget.app.offered(widget.session, widget.samples, _fromUs, _toUs);

  bool _fits(int from, int to) =>
      from < to && _points[to].timeUs - _points[from].timeUs >= _shortest;

  void _move(int from, int to) {
    if (_fits(from, to)) {
      setState(() {
        _from = from;
        _to = to;
      });
    }
  }

  int _nearest(double timeUs) {
    var best = 0;
    for (var i = 1; i < _points.length; i++) {
      if ((_points[i].timeUs - timeUs).abs() <
          (_points[best].timeUs - timeUs).abs()) {
        best = i;
      }
    }
    return best;
  }

  Future<void> _offer() async {
    setState(() => _sending = true);
    await widget.app.offer(
      widget.session,
      widget.samples,
      _friend!,
      fromUs: _fromUs,
      toUs: _toUs,
    );
    if (mounted) Navigator.pop(context, _friend!.name);
  }

  @override
  Widget build(BuildContext context) => MapPage(
    bar: const TopBar(title: 'Another driver'),
    open: 0.62,
    map: (context, covered) => _positions.isEmpty
        ? const SizedBox.shrink()
        : TrackMap(
            insets: covered,
            center: LatLng(
              _positions.first.latitude,
              _positions.first.longitude,
            ),
            fitTrace: true,
            trace: _positions,
            highlight: [
              for (final s in _positions)
                if (s.timeUs >= _points[_from].timeUs &&
                    s.timeUs <= _points[_to].timeUs)
                  s,
            ],
            finish: widget.session.track?.finish,
            sectors: widget.session.track?.sectors ?? const [],
          ),
    children: _content(context),
  );

  List<Widget> _content(BuildContext context) {
    final heading = Theme.of(context).textTheme.titleMedium;
    final taken = _taken, friend = _friend;
    return [
      Text('Who drove?', style: heading),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final f in widget.app.sync!.friends.people)
            ChoiceChip(
              label: Text(f.name),
              selected: f.id == friend?.id,
              onSelected: (_) =>
                  setState(() => _friend = (id: f.id, name: f.name)),
            ),
        ],
      ),
      if (_points.length > 2) ...[
        const SizedBox(height: 18),
        Text('Which part?', style: heading),
        const SizedBox(height: 4),
        _edge(
          'Started',
          _from,
          'Start of the session',
          (step) => _move(_from + step, _to),
        ),
        RangeSlider(
          min: _start.toDouble(),
          max: _end.toDouble(),
          values: RangeValues(
            _points[_from].timeUs.toDouble(),
            _points[_to].timeUs.toDouble(),
          ),
          semanticFormatterCallback: (v) => _clock(v.round()),
          onChanged: (v) => _move(_nearest(v.start), _nearest(v.end)),
        ),
        _edge(
          'Ended',
          _to,
          'End of the session',
          (step) => _move(_from, _to + step),
        ),
      ],
      const SizedBox(height: 14),
      _summary(),
      const SizedBox(height: 14),
      if (taken != null) ...[
        Text(
          'Some of this is already offered to ${taken.to.name}.',
          style: const TextStyle(color: Kt.danger),
        ),
        const SizedBox(height: 14),
      ],
      FilledButton(
        onPressed: friend == null || taken != null || _sending ? null : _offer,
        child: Text(
          friend == null ? 'Choose who drove' : 'Offer to ${friend.name}',
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Nothing changes until ${friend?.name ?? 'your friend'} accepts it. '
        'Then this part moves to them and you keep the rest.',
        style: Kt.label,
      ),
    ];
  }

  static String _clock(int timeUs) {
    final t = DateTime.fromMicrosecondsSinceEpoch(timeUs);
    return [
      t.hour,
      t.minute,
      t.second,
    ].map((n) => '$n'.padLeft(2, '0')).join(':');
  }

  Widget _edge(
    String title,
    int index,
    String atEnd,
    void Function(int step) move,
  ) {
    final p = _points[index];
    final what = switch (p) {
      _ when index == 0 || index == _points.length - 1 => atEnd,
      CutPoint(:final stopUs?, :final lap) =>
        'Stop of ${_length(stopUs)}${lap == null ? '' : ' in lap $lap'}',
      CutPoint(:final lap?) => 'Start of lap $lap',
      _ => null,
    };
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$title at ${_clock(p.timeUs)}', style: Kt.label),
              Text(
                what ?? '${_length(p.timeUs - _start)} after the start',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: '$title earlier',
          onPressed: index == 0 ? null : () => move(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          tooltip: '$title later',
          onPressed: index == _points.length - 1 ? null : () => move(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  static String _length(int us) {
    final s = (us / 1e6).round();
    return '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';
  }

  /// A lap in which the driver changed counts for neither.
  Widget _summary() {
    final laps = widget.timer?.laps ?? const <Lap>[];
    final from = _points[_from].timeUs, to = _points[_to].timeUs;
    Widget row(String who, Iterable<Lap> laps, Color color) {
      final best = LapTimer.bestOf(laps);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Text(count(laps.length, 'lap', 'laps'), style: Kt.label),
            SizedBox(
              width: 110,
              child: Text(
                formatLap(best?.durationUs),
                textAlign: TextAlign.end,
                style: Kt.time(22, color: color),
              ),
            ),
          ],
        ),
      );
    }

    if (laps.isEmpty) {
      return Text('${_length(to - from)} of driving.', style: Kt.label);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          children: [
            row(
              '${_friend?.name ?? 'Your friend'} gets',
              laps.where((l) => l.startUs >= from && l.endUs <= to),
              Kt.best,
            ),
            row(
              'You keep',
              laps.where((l) => l.endUs <= from || l.startUs >= to),
              Kt.text,
            ),
          ],
        ),
      ),
    );
  }
}
