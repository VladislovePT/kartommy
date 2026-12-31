import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/track.dart';
import '../core/weather.dart';
import '../data/store.dart';
import '../sync/friends.dart';
import 'all_laps_screen.dart';
import 'backup_screen.dart';
import 'home_screen.dart';
import 'glass.dart';
import 'kart_picker.dart';
import 'lap_map_screen.dart';
import 'pages.dart';
import 'publish_dialog.dart';
import 'theme.dart';
import 'track_builder_screen.dart';
import 'track_edit_screen.dart';
import 'track_map.dart';
import 'transfer_screen.dart';
import 'transfer_tiles.dart';
import 'weather_picker.dart';

class SessionScreen extends StatefulWidget {
  const SessionScreen(this.app, this.session, {super.key, this.friend});

  final AppController app;
  final SessionInfo session;

  /// Whose session it is, when it was downloaded from a friend.
  final Friend? friend;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  late SessionInfo _session = widget.session;
  List<Sample>? _samples;
  LapTimer? _timer;
  int? _selectedLap;

  /// The session being fetched to compare with.
  String? _loading;
  bool _allRivals = false;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.friend == null) widget.app.addListener(_closeWhenGone);
  }

  @override
  void dispose() {
    widget.app.removeListener(_closeWhenGone);
    super.dispose();
  }

  /// The friend who drove it accepted it, or another phone deleted it.
  void _closeWhenGone() {
    if (widget.app.sessions.any((s) => s.id == _session.id)) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || route.isFirst) return;
    Navigator.of(context).removeRoute(route);
  }

  Future<void> _transfer() async {
    final name = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => TransferScreen(
          widget.app,
          _session,
          samples: _samples!,
          timer: _timer,
        ),
      ),
    );
    if (name != null && mounted) {
      _say('$name can accept it under Friends once your phone has synced.');
    }
  }

  Future<void> _load() async {
    final samples = await _read(SessionRef(_session, widget.friend));
    if (!mounted) return;
    setState(() {
      _samples = samples;
      _useTrack(_session.track);
    });
  }

  Future<List<Sample>> _read(SessionRef ref) => switch (ref.friend) {
    null => widget.app.store.loadSamples(ref.info.id),
    final friend => widget.app.store.loadFriendSamples(friend.id, ref.info.id),
  };

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _share(bool shared) async {
    final updated = await widget.app.share(_session, shared);
    if (mounted) setState(() => _session = updated);
  }

  bool _publishing = false;

  Future<void> _publish(bool on) async {
    final app = widget.app;
    final choice = on ? await PublishDialog.show(context, app) : null;
    if (on && choice == null || !mounted) return;
    setState(() => _publishing = true);
    SessionInfo? updated;
    try {
      updated = choice == null
          ? await app.unpublish(_session)
          : await app.publish(_session, driver: choice.driver);
    } on FileSystemException {
      _say('This recording could not be read.');
    }
    if (!mounted) return;
    setState(() {
      _publishing = false;
      _session = updated ?? _session;
    });
    if (updated == null) return;
    if (on && updated.published == null) {
      _say('No lap here was timed well enough.');
    }
  }

  Future<void> _chooseKart() async {
    final chosen = await chooseKart(
      context,
      widget.app,
      track: _session.track,
      current: _session.kart,
    );
    if (chosen == null) return;
    await widget.app.setKart([_session], chosen.name);
    if (mounted) setState(() => _session = _session.withKart(chosen.name));
  }

  Future<void> _setWeather(Weather weather) async {
    setState(() => _session = _session.withWeather(weather));
    await widget.app.setWeather(_session, weather);
  }

  Future<void> _removeDownload() async {
    Navigator.pop(context);
    await widget.app.sync!.friends.remove(widget.friend!, _session);
  }

  /// Downloads a friend's session if needed, times it with this session's
  /// lines and puts the two side by side.
  Future<void> _compareWith(SessionRef ref) async {
    if (_loading != null) return;
    setState(() => _loading = _key(ref));
    String? problem;
    LapTimer? timer;
    List<Sample> samples = const [];
    try {
      final friend = ref.friend, sync = widget.app.sync;
      if (friend != null && !sync!.friends.isDownloaded(friend, ref.info)) {
        problem = await sync.download(friend, ref.info);
      }
      if (problem == null) {
        samples = await _read(ref);
        timer = LapTimer.replay(_session.track!, samples);
        if (timer.laps.isEmpty) {
          problem = 'No full laps over the start line of this session.';
        }
      }
    } on FileSystemException {
      problem = 'This recording could not be read.';
    }
    if (!mounted) return;
    setState(() => _loading = null);
    if (problem != null) return _say(problem);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => LapMapScreen(
          app: widget.app,
          timer: _timer!,
          samples: _samples!,
          lapNumber: _selectedLap,
          who: widget.friend?.name ?? 'You',
          other: OtherLaps(ref.who, timer!, samples),
        ),
      ),
    );
  }

  static String _key(SessionRef ref) => '${ref.friend?.id}/${ref.info.id}';

  void _useTrack(Track? track) {
    _timer = track == null ? null : LapTimer.replay(track, _samples!);
    _selectedLap = _timer?.best?.number;
  }

  Future<void> _retime(Track track) async {
    final updated = await widget.app.retime(_session, track, _samples!);
    if (!mounted) return;
    setState(() {
      _session = updated;
      _useTrack(track);
    });
  }

  Future<void> _newTrack() async {
    final track = await Navigator.push<Track>(
      context,
      MaterialPageRoute(
        builder: (_) => TrackBuilderScreen.fresh(widget.app, trace: _samples!),
      ),
    );
    if (track != null) await _retime(track);
  }

  Future<void> _editTrack() async {
    final track = await Navigator.push<Track>(
      context,
      MaterialPageRoute(
        builder: (_) => TrackEditScreen(
          widget.app,
          track: _session.track,
          trace: _samples!,
        ),
      ),
    );
    if (track != null) await _retime(track);
  }

  Future<void> _chooseTrack() async {
    final track = await showModalBottomSheet<Track>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final t in widget.app.tracks)
              ListTile(
                title: Text(t.name),
                onTap: () => Navigator.pop(context, t),
              ),
          ],
        ),
      ),
    );
    if (track != null) await _retime(track);
  }

  /// Takes the recording out of the cloud, or puts it back.
  Future<void> _cloud(bool on) async {
    final app = widget.app;
    if (!on && _inCloud) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Remove from the cloud?'),
          content: Text(
            [
              'It stays on this phone, and on your other phones that have it.',
              if (_session.shared || _session.published != null)
                'Friends can no longer download it, and its laps leave the '
                    'leaderboard.',
              'If you lose this phone, the session can be lost with it.',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (!(yes ?? false) || !mounted) return;
    }
    final updated = await app.keepInCloud(_session, on);
    if (mounted) setState(() => _session = updated);
  }

  bool get _inCloud =>
      widget.app.sync?.cloud?.sizes.containsKey(_session.id) ?? false;

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text('The recording cannot be brought back.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!(yes ?? false) || !mounted) return;
    Navigator.pop(context);
    await widget.app.deleteSession(_session);
  }

  @override
  Widget build(BuildContext context) {
    final samples = _samples;
    final bar = TopBar(
      title: _session.track?.name ?? 'No track',
      actions: [
        if (widget.friend != null)
          GlassMenu<VoidCallback>(
            onSelected: (action) => action(),
            items: (_) => [
              PopupMenuItem(
                value: _removeDownload,
                child: const Text('Remove from this phone'),
              ),
            ],
          )
        else if (samples != null)
          GlassMenu<VoidCallback>(
            onSelected: (action) => action(),
            items: (_) => [
              if (_session.track != null)
                PopupMenuItem(
                  value: _editTrack,
                  child: const Text('Adjust the lines'),
                ),
              if (widget.app.tracks.isNotEmpty)
                PopupMenuItem(
                  value: _chooseTrack,
                  child: const Text('Use another track'),
                ),
              PopupMenuItem(
                value: () => exportSession(context, widget.app, _session),
                child: const Text('Export to a file'),
              ),
              if (widget.app.canChooseCloud(_session))
                PopupMenuItem(
                  value: () => _cloud(!_session.inCloud),
                  child: Text(
                    !_session.inCloud
                        ? 'Put in the cloud'
                        : _inCloud
                        ? 'Remove from the cloud'
                        : 'Keep out of the cloud',
                  ),
                ),
              PopupMenuItem(
                value: _delete,
                child: const Text('Delete session'),
              ),
            ],
          ),
      ],
    );
    return MapPage(
      bar: bar,
      open: 0.5,
      map: (context, covered) => samples == null
          ? const Center(child: CircularProgressIndicator())
          : _map(samples, covered),
      children: samples == null ? const [] : _content(samples),
    );
  }

  Widget _map(List<Sample> samples, EdgeInsets covered) {
    final positions = samples.where((s) => s.positionValid).toList();
    if (positions.isEmpty) return const SizedBox.shrink();
    final lap = _timer?.laps.where((l) => l.number == _selectedLap).firstOrNull;
    return TrackMap(
      insets: covered,
      center: LatLng(positions.first.latitude, positions.first.longitude),
      fitTrace: true,
      trace: positions,
      highlight: lap == null
          ? const []
          : [
              for (final s in positions)
                if (s.timeUs >= lap.startUs && s.timeUs <= lap.endUs) s,
            ],
      finish: _session.track?.finish,
      sectors: _session.track?.sectors ?? const [],
    );
  }

  List<Widget> _content(List<Sample> samples) {
    final noPositions = !samples.any((s) => s.positionValid);
    final timer = _timer;
    return [
      Text(
        '${formatDate(_session.startedAt)}, '
        '${widget.friend?.name ?? _session.deviceName}'
        '${_session.from == null ? '' : 'from ${_session.from}'}'
        '${widget.friend != null && _session.kart != null ? ', ${_session.kart}' : ''}'
        '${widget.friend != null && _session.weather == Weather.wet ? ', wet' : ''}',
        style: Kt.label,
      ),
      const SizedBox(height: 16),
      if (widget.friend == null) ...[
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.sports_motorsports),
                title: Text(_session.kart ?? 'Kart not set'),
                subtitle: const Text('Best laps are kept for each kart'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _chooseKart,
              ),
              WeatherTile(_session.weather, onChanged: _setWeather),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      _sharing(),
      _transfers(),
      if (noPositions)
        const Text('This session has no GPS positions.')
      else if (timer == null && widget.friend != null)
        const Text('No start line was set for this session.')
      else if (timer == null) ...[
        const Text(
          'Put a start/finish line on this drive to get your '
          'lap times.',
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _newTrack,
          child: const Text('Make a track from this drive'),
        ),
      ] else if (timer.laps.isEmpty)
        Text(
          widget.friend != null
              ? 'No full laps.'
              : 'No full laps. If you did drive some, check the start '
                    'line and its direction with "Adjust the lines" in '
                    'the menu.',
        )
      else ...[
        if (LapMapScreen.canCompare(timer)) ...[
          FilledButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => LapMapScreen(
                  app: widget.app,
                  timer: timer,
                  samples: samples,
                  lapNumber: _selectedLap,
                ),
              ),
            ),
            icon: const Icon(Icons.compare_arrows),
            label: const Text('Compare laps on the track'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => AllLapsScreen(
                  app: widget.app,
                  timer: timer,
                  samples: samples,
                ),
              ),
            ),
            icon: const Icon(Icons.layers_outlined),
            label: const Text('See all laps together'),
          ),
          const SizedBox(height: 20),
        ],
        _rivals(),
        _laps(timer),
      ],
    ];
  }

  /// Only for someone who is signed in.
  Widget _sharing() {
    final sync = widget.app.sync;
    if (sync == null || widget.friend != null) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: Listenable.merge([sync, sync.friends]),
      builder: (context, _) => !sync.signedIn || sync.friends.serverTooOld
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [_shareSwitch(), _publishSwitch()]),
              ),
            ),
    );
  }

  Widget _publishSwitch() {
    final published = _session.published;
    final why = widget.app.whyNotPublish(_session);
    final driver = published?.driver;
    return SwitchListTile(
      title: const Text('Leaderboard'),
      subtitle: Text(
        published != null
            ? 'The fastest laps${driver == null ? '' : ' of $driver'} count '
                  'for the top 20 of this track.'
            : why ?? 'Put the fastest laps in the top 20 of this track.',
      ),
      value: published != null,
      onChanged: _publishing || published == null && why != null
          ? null
          : _publish,
    );
  }

  Widget _shareSwitch() => SwitchListTile(
    title: const Text('Share with friends'),
    subtitle: Text(
      !_session.shared && !widget.app.canShare(_session)
          ? 'You already share '
                '${AppController.maxSharedSimulated} simulated '
                'sessions. Stop sharing one of them first.'
          : _session.shared
          ? 'Everyone on your server can download it. If you '
                'stop sharing, copies they have stay with them.'
          : 'Only you can see this session.',
    ),
    value: _session.shared,
    onChanged: _session.shared || widget.app.canShare(_session) ? _share : null,
  );

  /// For when a friend drove, and what was offered already.
  Widget _transfers() {
    final app = widget.app, sync = app.sync;
    if (sync == null || widget.friend != null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([sync, sync.friends, sync.transfers]),
      builder: (context, _) {
        final sent = sync.transfers.of(_session.id).toList();
        final more = app.canTransfer && !sent.any((t) => t.whole);
        if (sent.isEmpty && !more) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final t in sent) SentTile(app, t, key: ValueKey(t.id)),
                if (more)
                  ListTile(
                    leading: const Icon(Icons.swap_horiz_rounded),
                    title: const Text('Another driver?'),
                    subtitle: const Text(
                      'Give all or part of this to the friend who drove',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _transfer,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Other people's sessions at this track.
  Widget _rivals() {
    final app = widget.app;
    return ListenableBuilder(
      listenable: Listenable.merge([app, app.sync, app.sync?.friends]),
      builder: (context, _) {
        final all = app.rivals(_session, widget.friend);
        if (all.isEmpty) return const SizedBox.shrink();
        const few = 4;
        final shown = _allRivals ? all : all.take(few);
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Text(
                    widget.friend == null
                        ? 'Compare with friends'
                        : 'Compare with',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final ref in shown) _rival(ref),
                if (all.length > shown.length)
                  TextButton(
                    onPressed: () => setState(() => _allRivals = true),
                    child: Text('Show all ${all.length}'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _rival(SessionRef ref) {
    final friend = ref.friend;
    final here =
        friend == null ||
        widget.app.sync!.friends.isDownloaded(friend, ref.info);
    return ListTile(
      title: Text(ref.who, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          formatDate(ref.info.startedAt),
          ?ref.info.kart,
          if (ref.info.weather == Weather.wet) 'wet',
          if (ref.info.simulated) 'simulated',
        ].join(', '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(formatLap(ref.info.bestLapUs), style: Kt.time(25)),
          const SizedBox(width: 12),
          SizedBox.square(
            dimension: 24,
            child: _loading == _key(ref)
                ? const CircularProgressIndicator(strokeWidth: 3)
                : Icon(
                    here ? Icons.compare_arrows : Icons.download,
                    semanticLabel: here ? 'Compare' : 'Download and compare',
                  ),
          ),
        ],
      ),
      onTap: () => _compareWith(ref),
    );
  }

  Widget _laps(LapTimer timer) {
    final best = timer.best;
    final sectors = timer.track.sectors.isEmpty
        ? 0
        : timer.track.sectors.length + 1;
    final bestSectors = [
      for (var i = 0; i < sectors; i++) timer.bestSectorUs(i),
    ];
    Text cell(String text, Color color, {double size = 16}) => Text(
      text,
      style: TextStyle(
        fontSize: size,
        color: color,
        fontFeatures: Kt.digits,
        fontWeight: size > 16 ? FontWeight.w700 : FontWeight.w400,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (best != null) ...[
          const Text('Best lap', style: Kt.label),
          Text(formatLap(best.durationUs), style: Kt.time(52, color: Kt.best)),
          const SizedBox(height: 16),
        ],
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            showCheckboxColumn: false,
            horizontalMargin: 8,
            columnSpacing: 22,
            columns: [
              const DataColumn(label: Text('Lap')),
              const DataColumn(label: Text('Time'), numeric: true),
              const DataColumn(label: Text('Gap'), numeric: true),
              for (var i = 0; i < sectors; i++)
                DataColumn(label: Text('S${i + 1}'), numeric: true),
            ],
            rows: [
              for (final l in timer.laps)
                DataRow(
                  selected: l.number == _selectedLap,
                  onSelectChanged: (_) =>
                      setState(() => _selectedLap = l.number),
                  cells: [
                    DataCell(cell('${l.number}', Kt.muted)),
                    DataCell(
                      cell(
                        '${l.approximate ? '≈ ' : ''}${formatLap(l.durationUs)}',
                        identical(l, best) ? Kt.best : Kt.text,
                        size: 17,
                      ),
                    ),
                    DataCell(
                      cell(
                        best == null || identical(l, best)
                            ? ''
                            : formatDelta(l.durationUs - best.durationUs),
                        Kt.muted,
                      ),
                    ),
                    for (var i = 0; i < sectors; i++)
                      DataCell(
                        cell(
                          formatLap(l.sectorsUs[i]),
                          l.sectorsUs[i] != null &&
                                  l.sectorsUs[i] == bestSectors[i] &&
                                  !l.approximate
                              ? Kt.best
                              : Kt.text,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text('Tap a lap to see its line on the map.', style: Kt.label),
        if (timer.laps.any((l) => l.approximate))
          const Text(
            '≈ means the GPS dropped out at a timing line.',
            style: Kt.label,
          ),
      ],
    );
  }
}
