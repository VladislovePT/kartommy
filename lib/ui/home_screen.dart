import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/venues.dart';
import '../device/kart_device.dart';
import '../sync/transfers.dart';
import 'about_screen.dart';
import 'sport_tab.dart';
import 'device_screen.dart';
import 'friend_requests.dart';
import 'glass.dart';
import 'kart_picker.dart';
import 'live_now.dart';
import 'live_screen.dart';
import 'pages.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'sign_in_invite.dart';
import 'sync_button.dart';
import 'theme.dart';
import 'track_list.dart';
import 'tracks_screen.dart';
import 'transfer_tiles.dart';
import 'weather_picker.dart';

String formatDate(DateTime utc) {
  final d = utc.toLocal();
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

enum _Tab {
  drive('Drive', Icons.sports_motorsports_outlined),
  tracks('Tracks', Icons.route_outlined),
  sport('Sport', Icons.emoji_events_outlined),
  friends('Friends', Icons.people_outline_rounded);

  const _Tab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen(this.app, {super.key});

  final AppController app;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  _Tab _tab = _Tab.drive;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    unawaited(_offerUpdate());
  }

  /// Asks once each time the app is opened, and only if there is something to
  /// install.
  Future<void> _offerUpdate() async {
    final updater = app.updater;
    if (updater == null || !updater.canInstall) return;
    await updater.check(quiet: true);
    final release = updater.release;
    // Not over another page, where the user is busy by now.
    if (release?.file == null ||
        !mounted ||
        app.live != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final update = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('Update to ${release!.version}?'),
        content: Text(
          release.notes.isEmpty
              ? 'A new version of KarTommy is out.'
              : release.notes,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (update != true || !mounted) return;
    // Shows the download, and what to do when it fails.
    _push(AboutScreen(app));
    unawaited(updater.update());
  }

  void _open(_Tab tab) {
    setState(() => _tab = tab);
    // Requests and answers may have come since the last sync.
    if (tab == _Tab.friends) unawaited(app.sync?.refreshFriends());
  }

  void _push(Widget screen) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => screen));

  Future<void> _start() async {
    await app.startSession();
    if (mounted) _push(LiveScreen(app));
  }

  Future<void> _chooseKart() async {
    final chosen = await chooseKart(
      context,
      app,
      track: app.selectedTrack,
      current: app.selectedKart,
    );
    if (chosen != null) await app.selectKart(chosen.name);
  }

  static const _barHeight = 66.0;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _tab == _Tab.drive,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _tab = _Tab.drive);
    },
    child: Scaffold(
      // The keyboard of a page above must not squeeze this one.
      resizeToAvoidBottomInset: false,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          app,
          app.sync,
          app.sync?.friends,
          app.sync?.transfers,
          app.sync?.events,
        ]),
        builder: (context, _) => LayoutBuilder(
          builder: (context, room) {
            final safe = MediaQuery.paddingOf(context);
            final upright = room.maxHeight >= room.maxWidth;
            final bottom = max(14.0, safe.bottom) + _barHeight + 14;
            final top = safe.top + TopBar.height;
            final side = min(room.maxWidth * 0.5, 420.0);
            final drive = _tab == _Tab.drive;
            return Stack(
              fit: StackFit.expand,
              children: [
                TrackBackdrop(
                  app,
                  dim: drive ? 0 : 0.55,
                  layout: drive,
                  covered: upright
                      ? EdgeInsets.only(top: top, bottom: bottom + 320)
                      : EdgeInsets.only(right: side, top: 20, bottom: 14),
                ),
                switch (_tab) {
                  _Tab.drive => Align(
                    alignment: upright
                        ? Alignment.bottomCenter
                        : Alignment.bottomRight,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        top,
                        12 + (upright ? 0 : safe.right),
                        bottom,
                      ),
                      child: SizedBox(
                        width: upright ? null : side - 12,
                        child: _drive(low: room.maxHeight < 480),
                      ),
                    ),
                  ),
                  final tab => PullToSync(
                    app.sync,
                    child: ListView(
                      key: ValueKey(tab),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        16 + safe.left,
                        top + 8,
                        16 + safe.right,
                        bottom + 8,
                      ),
                      children: [
                        if (tab == _Tab.tracks)
                          TrackList(
                            app,
                            onChosen: () => setState(() => _tab = _Tab.drive),
                          )
                        else if (tab == _Tab.sport)
                          SportTab(app)
                        else
                          ..._friends(),
                      ],
                    ),
                  ),
                },
                if (!drive)
                  const Align(
                    alignment: Alignment.topCenter,
                    child: TopShade(),
                  ),
                if (drive)
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 0, 0),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Image(
                          image: const AssetImage('assets/logo.png'),
                          // Leaves room for the buttons on a small phone.
                          height: room.maxWidth < 360 ? 56 : 76,
                          filterQuality: FilterQuality.medium,
                          semanticLabel: 'KarTommy',
                        ),
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.topCenter,
                  child: TopBar(
                    middle: drive ? const SizedBox() : null,
                    title: _tab.label,
                    actions: [
                      if (app.sync case final sync? when drive)
                        SyncButton(sync),
                      if (_tab == _Tab.friends && canRename(app))
                        GlassIconButton(
                          tooltip: 'Your driver profile',
                          onPressed: () => editProfile(context, app),
                          icon: Icons.badge_outlined,
                        ),
                      GlassIconButton(
                        tooltip: 'Settings',
                        onPressed: () => _push(SettingsScreen(app)),
                        icon: Icons.tune_rounded,
                      ),
                    ],
                  ),
                ),
                Align(
                  alignment: upright
                      ? Alignment.bottomCenter
                      : Alignment.bottomRight,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      0,
                      12 + (upright ? 0 : safe.right),
                      max(14, safe.bottom),
                    ),
                    child: SizedBox(
                      width: upright ? null : side - 12,
                      child: _tabs(),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _tabs() => Glass(
    radius: _barHeight / 2,
    blur: 5,
    tint: const Color(0x80121820),
    child: SizedBox(
      height: _barHeight,
      child: Row(
        children: [
          for (final t in _Tab.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: t == _tab,
                child: InkWell(
                  borderRadius: BorderRadius.circular(_barHeight / 2),
                  onTap: () => _open(t),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: ShapeDecoration(
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: Colors.white.withValues(
                              alpha: t == _tab ? 0.3 : 0,
                            ),
                          ),
                        ),
                        color: Colors.white.withValues(
                          alpha: t == _tab ? 0.14 : 0,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Badge.count(
                            count: _waiting(t),
                            isLabelVisible: _waiting(t) > 0,
                            child: Icon(
                              t.icon,
                              size: 24,
                              color: t == _tab ? Kt.slow : Kt.text,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              t.label,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.25,
                                fontWeight: FontWeight.w600,
                                color: t == _tab ? Kt.slow : Kt.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  /// [low] is for a phone held sideways, where everything has to fit in less
  /// height.
  Widget _drive({required bool low}) {
    final track = app.selectedTrack;
    final kart = app.selectedKart, best = app.bestHere;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Glass.pane(
            radius: 34,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The button stays in sight when the rest has to scroll.
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(4, low ? 5 : 6, 4, 0),
                    child: ListTileTheme.merge(
                      dense: false,
                      minVerticalPadding: low ? 2 : null,
                      minTileHeight: low ? 53 : null,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            onTap: () => _push(TracksScreen(app)),
                            shape: _tile,
                            leading: Icon(
                              Icons.flag_rounded,
                              color: track == null ? Kt.muted : Kt.good,
                            ),
                            title: Text(
                              track?.name ?? 'Choose a track',
                              style: TextStyle(
                                fontSize: low ? 17 : 20,
                                height: 1.15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              track == null
                                  ? 'You can also record without one'
                                  : venueOf(track)?.place ?? 'Your own track',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                          ),
                          if (track != null) ...[
                            Divider(
                              height: low ? 1 : 6,
                              indent: 16,
                              endIndent: 16,
                            ),
                            ListTile(
                              onTap: _chooseKart,
                              shape: _tile,
                              leading: Icon(
                                Icons.sports_motorsports,
                                color: kart == null ? Kt.muted : Kt.good,
                              ),
                              title: Text(kart ?? 'Choose the kart'),
                              subtitle: Text(
                                best != null
                                    ? 'Your best lap'
                                    : kart == null
                                    ? 'Best laps are kept for each kart'
                                    : 'No laps with it here yet',
                              ),
                              trailing: best == null
                                  ? const Icon(Icons.chevron_right)
                                  : Text(
                                      formatLap(best),
                                      style: Kt.time(30, color: Kt.best),
                                    ),
                            ),
                            Divider(
                              height: low ? 1 : 6,
                              indent: 16,
                              endIndent: 16,
                            ),
                            WeatherTile(
                              app.weather,
                              onChanged: app.selectWeather,
                            ),
                          ],
                          Divider(
                            height: low ? 1 : 6,
                            indent: 16,
                            endIndent: 16,
                          ),
                          ListTile(
                            onTap: () => _push(DeviceScreen(app)),
                            shape: _tile,
                            leading: Icon(
                              Icons.sensors,
                              color: app.ready ? Kt.good : Kt.muted,
                            ),
                            title: Text(
                              app.device?.name ?? 'Connect your RaceBox',
                            ),
                            subtitle: ValueListenableBuilder(
                              valueListenable: app.latest,
                              builder: (context, s, _) => Text(_status(s)),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: low
                      ? const EdgeInsets.fromLTRB(14, 4, 14, 10)
                      : const EdgeInsets.fromLTRB(18, 8, 18, 14),
                  child: SizedBox(
                    width: double.infinity,
                    height: low ? 48 : null,
                    child: FilledButton(
                      onPressed: app.ready ? _start : null,
                      child: Text(
                        track == null
                            ? 'Record without a track'
                            : 'Start recording',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static const _tile = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(28)),
  );

  /// Sessions that friends recorded while the user drove.
  List<OfferedSession> get _offers => app.sync?.transfers.received ?? const [];

  /// What waits for the user on a tab.
  int _waiting(_Tab tab) => switch (tab) {
    _Tab.friends => _offers.length + (app.sync?.friends.received.length ?? 0),
    _Tab.sport => app.sync?.events.asking.length ?? 0,
    _ => 0,
  };

  List<Widget> _friends() {
    final sync = app.sync;
    final list = sync?.friends;
    final friends = list?.people ?? const [];
    final hint = sync == null || !sync.signedIn
        ? null
        : sync.friends.serverTooOld ||
              sync.friends.code == null && sync.lastSync != null
        ? 'Your server needs an update before you can choose your '
              'friends. Until then nobody can watch you live.'
        : sync.transfers.serverTooOld
        ? 'Your server needs an update before you can hand sessions to the '
              'friend who drove. Run its installer again.'
        : friends.isEmpty && sync.lastSync != null
        ? 'Nobody here yet. Add a friend with their code, or send them yours.'
        : null;
    return [
      for (final o in _offers)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OfferTile(app, o, key: ValueKey(o.id)),
        ),
      for (final p in list?.received ?? const <Person>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: RequestTile(app, p, key: ValueKey(p.id)),
        ),
      if (sync != null && sync.signedIn)
        LiveNow(app)
      else
        SignInInvite(
          sync,
          'Share sessions with friends, compare your laps and watch each other '
          'live. This needs an account.',
        ),
      if (list?.code != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.person_add_alt_1, color: Kt.slow),
              title: const Text('Add a friend'),
              subtitle: const Text('With their code, or send them yours.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(AddFriendScreen(app)),
            ),
          ),
        ),
      for (final f in friends)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FriendTile(app, f),
        ),
      for (final p in list?.sent ?? const <Person>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AskedTile(app, p, key: ValueKey(p.id)),
        ),
      if (hint != null) Text(hint, style: Kt.label),
    ];
  }

  String _status(Sample? s) {
    if (app.device == null) return 'Or try the simulated kart';
    if (app.link == LinkState.connecting) return 'Connecting…';
    if (app.link == LinkState.disconnected) {
      return 'Not found. Trying again. Is it switched on?';
    }
    if (!app.receiving || s == null) return 'Connected, waiting for data';
    final battery = 'Battery ${s.battery}%${s.charging ? ', charging' : ''}';
    return s.usable
        ? 'Ready, ${s.satellites} satellites. $battery'
        : 'Waiting for GPS, ${s.satellites} satellites. $battery';
  }
}
