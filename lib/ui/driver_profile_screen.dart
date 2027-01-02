import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_controller.dart';
import '../core/venues.dart';
import '../data/face.dart';
import '../sync/driver_profile.dart';
import '../sync/friends.dart';
import 'crop_screen.dart';
import 'event_parts.dart';
import 'pages.dart';
import 'profile_screen.dart';
import 'theme.dart';

IconData iconOf(LinkSite site) => switch (site) {
  LinkSite.sws => Icons.emoji_events_outlined,
  LinkSite.racefacer => Icons.timer_outlined,
  LinkSite.instagram => Icons.photo_camera_outlined,
  LinkSite.facebook => Icons.facebook,
  LinkSite.youtube => Icons.smart_display_outlined,
  LinkSite.tiktok => Icons.tiktok,
};

/// Opens the page of any driver: that of a friend with their sessions, the
/// user's own to change it.
Future<void> openDriver(
  BuildContext context,
  AppController app,
  String id,
  String name,
) {
  final friends = app.sync!.friends;
  return Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => id == friends.myId && friends.mine != null
          ? DriverProfileScreen(app)
          : friends.current.any((f) => f.id == id)
          ? FriendScreen(app, id)
          : DriverScreen(app, id, name),
    ),
  );
}

/// The letter of somebody, which opens their page.
class DriverButton extends StatelessWidget {
  const DriverButton(this.app, this.id, this.name, {super.key});

  final AppController app;
  final String id, name;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Profile of $name',
    padding: const EdgeInsets.all(4),
    onPressed: () => openDriver(context, app, id, name),
    icon: Avatar(name, id: id, photo: app.sync?.picture(id)),
  );
}

/// The profile of someone who is not a friend, if it is public.
class DriverScreen extends StatefulWidget {
  const DriverScreen(this.app, this.id, this.name, {super.key});

  final AppController app;
  final String id, name;

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  late final _found = widget.app.sync!.driver(widget.id);

  @override
  Widget build(BuildContext context) {
    final sync = widget.app.sync!;
    return ListPage(
      app: widget.app,
      title: 'Driver profile',
      body: (context, padding) => FutureBuilder(
        future: _found,
        builder: (context, answer) {
          final (driver, problem) = answer.data ?? (null, null);
          return ListenableBuilder(
            listenable: sync,
            builder: (context, _) => ListView(
              padding: padding,
              children: [
                DriverCard(
                  driver ??
                      Driver(widget.id, widget.name, const DriverProfile()),
                  photo: sync.picture(widget.id, driver?.profile.photo),
                ),
                const SizedBox(height: 16),
                if (!answer.hasData)
                  const Center(child: CircularProgressIndicator())
                else if (driver == null)
                  Text(
                    problem ??
                        (sync.friends.mine == null
                            ? 'Your server needs an update before it can show '
                                  'profiles.'
                            : '${widget.name} shows the profile only to '
                                  'friends.'),
                    style: Kt.label,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Who a driver is: picture, name, favourite track and pages elsewhere.
class DriverCard extends StatelessWidget {
  const DriverCard(this.driver, {super.key, this.photo});

  final Driver driver;
  final ImageProvider? photo;

  /// Opens a link in its own app or the browser. Tests replace it.
  @visibleForTesting
  static Future<bool> Function(Uri link) open = _open;

  static Future<bool> _open(Uri link) =>
      launchUrl(link, mode: LaunchMode.externalApplication);

  Future<void> _go(BuildContext context, Uri link) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await open(link);
    } catch (e) {
      debugPrint('Not opened: $e');
    }
    if (!opened) say(messenger, 'This phone could not open the link.');
  }

  @override
  Widget build(BuildContext context) {
    final links = driver.profile.links;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Avatar(driver.name, id: driver.id, size: 88, photo: photo),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        driver.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (driver.profile.track case final track?) ...[
                        const SizedBox(height: 6),
                        const Text('Favourite track', style: Kt.label),
                        Text(
                          track.name,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (links.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                children: [
                  for (final MapEntry(key: site, value: link) in links.entries)
                    ActionChip(
                      avatar: Icon(iconOf(site), color: Kt.text),
                      label: Text(site.label),
                      tooltip: site.nameIn(link) ?? link.host,
                      onPressed: () => _go(context, link),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Where the user says what others see of them.
class DriverProfileScreen extends StatefulWidget {
  const DriverProfileScreen(this.app, {super.key});

  final AppController app;

  /// Lets the user choose a picture. Tests replace it.
  @visibleForTesting
  static Future<Uint8List?> Function() pick = _pick;

  static Future<Uint8List?> _pick() async => (await ImagePicker().pickImage(
    source: ImageSource.gallery,
    // Enough to cut a face out of a photo of a whole kart.
    maxWidth: 3000,
    maxHeight: 3000,
    requestFullMetadata: false,
  ))?.readAsBytes();

  @override
  State<DriverProfileScreen> createState() => _DriverProfileScreenState();
}

class _DriverProfileScreenState extends State<DriverProfileScreen> {
  late final FriendList _list = widget.app.sync!.friends;
  late final DriverProfile _before = _list.mine ?? const DriverProfile();
  late final String _nameBefore = _list.myName ?? '';
  late final _name = TextEditingController(text: _nameBefore);
  late final _links = {
    for (final site in LinkSite.values)
      site: TextEditingController(text: _shown(site)),
  };
  late FavouriteTrack? _track = _before.track;
  late bool _public = _before.public;
  Map<LinkSite, String> _problems = const {};
  String? _nameProblem;

  /// The new picture, or null when it goes away. Only with [_changesPhoto].
  Uint8List? _photo;
  bool _changesPhoto = false;
  bool _busy = false;

  /// What the field of a site has at first.
  String _shown(LinkSite site) => switch (_before.links[site]) {
    final link? => site.nameIn(link) ?? '$link',
    null => '',
  };

  bool get _changed =>
      _changesPhoto ||
      _track != _before.track ||
      _public != _before.public ||
      _name.text.trim() != _nameBefore ||
      _links.entries.any((e) => e.value.text.trim() != _shown(e.key));

  @override
  void initState() {
    super.initState();
    for (final field in [_name, ..._links.values]) {
      // Whether the page may simply be left.
      field.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _links.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _choose() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picture = await DriverProfileScreen.pick();
      if (picture == null) return;
      final image = await readPicture(picture);
      try {
        if (!mounted) return;
        final part = await Navigator.push<Rect>(
          context,
          MaterialPageRoute(builder: (_) => CropScreen(image)),
        );
        if (part == null) return;
        final face = await makeFace(image, part);
        if (!mounted) return;
        setState(() {
          _photo = face;
          _changesPhoto = true;
        });
      } finally {
        image.dispose();
      }
    } catch (e) {
      debugPrint('No picture: $e');
      say(messenger, 'This picture could not be read. Try another one.');
    }
  }

  Future<void> _chooseTrack() async {
    final tracks = <FavouriteTrack>{
      // Perhaps one that is no longer on this phone.
      ?_track,
      for (final v in mainVenues) (id: v.id, name: v.name),
      for (final t in widget.app.ownTracks) (id: t.id, name: t.name),
    }.toList()..sort((a, b) => a.name.compareTo(b.name));
    final chosen = await showModalBottomSheet<(FavouriteTrack?,)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Which track do you like best?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final t in [null, ...tracks])
              ListTile(
                leading: Icon(
                  t == _track ? Icons.check_circle : Icons.circle_outlined,
                  color: Kt.slow,
                ),
                title: Text(t?.name ?? 'None'),
                onTap: () => Navigator.pop(context, (t,)),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => _track = chosen.$1);
  }

  void _removePhoto() => setState(() {
    _photo = null;
    // Nothing to tell the server when there was none before.
    _changesPhoto = _before.photo != null;
  });

  Future<void> _save() async {
    final name = _name.text.trim();
    final links = <LinkSite, Uri>{}, problems = <LinkSite, String>{};
    for (final MapEntry(key: site, value: field) in _links.entries) {
      if (field.text.trim().isEmpty) continue;
      if (site.parse(field.text) case final link?) {
        links[site] = link;
      } else {
        problems[site] = site.handle == null
            ? 'Paste the link of your page on ${site.hosts.first}.'
            : 'Type your name there, or paste a link to ${site.hosts.first}.';
      }
    }
    setState(() {
      _problems = problems;
      _nameProblem = name.isEmpty ? 'Others need a name to see.' : null;
    });
    if (problems.isNotEmpty || name.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await widget.app.sync!.saveProfile(
      name,
      DriverProfile(links: links, track: _track, public: _public),
      changesPhoto: _changesPhoto,
      photo: _photo,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) return say(messenger, problem);
    say(messenger, 'Saved.');
    Navigator.pop(context);
  }

  Future<void> _leave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave without saving?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed && !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_busy) _leave();
    },
    child: ListPage(
      app: widget.app,
      title: 'Your driver profile',
      bottom: FilledButton(
        onPressed: _busy ? null : _save,
        child: const Text('Save'),
      ),
      body: (context, padding) => SingleChildScrollView(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _picture(),
            const SizedBox(height: 18),
            _card([
              TextField(
                controller: _name,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Name',
                  counterText: '',
                  errorText: _nameProblem,
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.flag_rounded,
                      color: _track == null ? Kt.muted : Kt.good,
                    ),
                    title: Text(_track?.name ?? 'Choose a track'),
                    subtitle: const Text('Favourite track'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : _chooseTrack,
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  SwitchListTile(
                    value: _public,
                    onChanged: _busy
                        ? null
                        : (on) => setState(() => _public = on),
                    title: const Text('Public profile'),
                    subtitle: Text(
                      _public
                          ? 'Everyone who uses this server can open it, for '
                                'example from a leaderboard.'
                          : 'Only your friends can open it. Others still see '
                                'your name in events and on leaderboards.',
                    ),
                  ),
                ],
              ),
            ),
            const SectionTitle('Your pages, if you like'),
            _card([
              for (final MapEntry(key: site, value: field) in _links.entries)
                TextField(
                  controller: field,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    icon: Icon(iconOf(site)),
                    labelText: site.label,
                    hintText: site.handle == null
                        ? 'Link of your page'
                        : 'Name or link',
                    errorText: _problems[site],
                    errorMaxLines: 3,
                  ),
                ),
            ]),
          ],
        ),
      ),
    ),
  );

  Widget _card(List<Widget> fields) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      child: Column(
        children: [
          for (final (i, f) in fields.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            f,
          ],
        ],
      ),
    ),
  );

  Widget _picture() {
    const size = 128.0;
    final me = _list.myId ?? '';
    final photo = _changesPhoto
        ? (_photo == null ? null : MemoryImage(_photo!))
        : widget.app.sync!.picture(me);
    final has = _photo != null || !_changesPhoto && _before.photo != null;
    return Column(
      children: [
        Semantics(
          button: true,
          label: 'Choose a picture',
          child: GestureDetector(
            onTap: _busy ? null : _choose,
            child: Avatar(_nameBefore, id: me, size: size, photo: photo),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton.icon(
              onPressed: _busy ? null : _choose,
              icon: const Icon(Icons.photo_outlined),
              label: Text(has ? 'Change picture' : 'Add a picture'),
            ),
            if (has)
              TextButton(
                onPressed: _busy ? null : _removePhoto,
                child: const Text('Remove'),
              ),
          ],
        ),
      ],
    );
  }
}
