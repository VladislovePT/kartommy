import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_controller.dart';
import '../data/face.dart';
import '../sync/driver_profile.dart';
import '../sync/friends.dart';
import 'event_parts.dart';
import 'pages.dart';
import 'theme.dart';

IconData iconOf(LinkSite site) => switch (site) {
  LinkSite.sws => Icons.emoji_events_outlined,
  LinkSite.racefacer => Icons.timer_outlined,
  LinkSite.instagram => Icons.photo_camera_outlined,
  LinkSite.facebook => Icons.facebook,
  LinkSite.youtube => Icons.smart_display_outlined,
  LinkSite.tiktok => Icons.tiktok,
};

/// Who a friend is: picture, name and their pages elsewhere.
class DriverCard extends StatelessWidget {
  const DriverCard(this.friend, {super.key, this.photo});

  final Friend friend;
  final File? photo;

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
    final links = friend.profile.links;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Avatar(friend.name, id: friend.id, size: 88, photo: photo),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    friend.name,
                    style: Theme.of(context).textTheme.titleLarge,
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

/// Where the user says what friends see of them.
class DriverProfileScreen extends StatefulWidget {
  const DriverProfileScreen(this.app, {super.key});

  final AppController app;

  /// Lets the user choose a picture. Tests replace it.
  @visibleForTesting
  static Future<Uint8List?> Function() pick = _pick;

  static Future<Uint8List?> _pick() async => (await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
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
      final face = await makeFace(picture);
      if (!mounted) return;
      setState(() {
        _photo = face;
        _changesPhoto = true;
      });
    } catch (e) {
      debugPrint('No picture: $e');
      say(messenger, 'This picture could not be read. Try another one.');
    }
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
      _nameProblem = name.isEmpty ? 'Friends need a name to see.' : null;
    });
    if (problems.isNotEmpty || name.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await widget.app.sync!.saveProfile(
      name,
      links,
      changesPhoto: _changesPhoto,
      photo: _photo,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) return say(messenger, problem);
    say(messenger, 'Saved. Your friends see it the next time they look.');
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
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 14, 4, 0),
              child: Text(
                'Only your friends see the picture and the links. Your name '
                'is also in events and on leaderboards.',
                style: Kt.label,
              ),
            ),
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
    final saved = _changesPhoto ? null : _list.faceOf(_list.myId);
    final has = _photo != null || !_changesPhoto && _before.photo != null;
    return Column(
      children: [
        Semantics(
          button: true,
          label: 'Choose a picture',
          child: GestureDetector(
            onTap: _busy ? null : _choose,
            child: switch (_photo) {
              final photo? => ClipOval(
                child: Image.memory(
                  photo,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
              null => Avatar(
                _nameBefore,
                id: _list.myId ?? '',
                size: size,
                photo: saved,
              ),
            },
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
