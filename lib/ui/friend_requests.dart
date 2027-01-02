import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_controller.dart';
import '../sync/friends.dart';
import '../sync/transfers.dart';
import 'code_boxes.dart';
import 'driver_profile_screen.dart';
import 'event_parts.dart';
import 'pages.dart';
import 'theme.dart';

const _whatFriendsSee =
    'Friends see the sessions that you share, and can watch you live while you '
    'drive. You can turn that off in the Friends tab.';

/// Someone who wants to be the user's friend.
class RequestTile extends StatefulWidget {
  const RequestTile(this.app, this.person, {super.key});

  final AppController app;
  final Person person;

  @override
  State<RequestTile> createState() => _RequestTileState();
}

class _RequestTileState extends State<RequestTile> {
  bool _busy = false;

  Future<void> _answer(bool accept) async {
    final messenger = ScaffoldMessenger.of(context), person = widget.person;
    setState(() => _busy = true);
    final problem = await widget.app.sync!.answerFriend(person, accept: accept);
    if (mounted) setState(() => _busy = false);
    if (problem != null || accept) {
      say(messenger, problem ?? 'You and ${person.name} are friends now.');
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DriverButton(widget.app, widget.person.id, widget.person.name),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${widget.person.name} wants to be your friend',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(_whatFriendsSee, style: Kt.label),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _answer(false),
                  child: const Text('Decline'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : () => _answer(true),
                  child: const Text('Accept'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Someone who did not answer the user's request yet.
class AskedTile extends StatefulWidget {
  const AskedTile(this.app, this.person, {super.key});

  final AppController app;
  final Person person;

  @override
  State<AskedTile> createState() => _AskedTileState();
}

class _AskedTileState extends State<AskedTile> {
  bool _busy = false;

  Future<void> _takeBack() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await widget.app.sync!.removeFriend(widget.person.id);
    if (mounted) setState(() => _busy = false);
    if (problem != null) say(messenger, problem);
  }

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Avatar(widget.person.name, id: widget.person.id),
      title: Text(
        widget.person.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: const Text('Has not answered yet'),
      trailing: TextButton(
        onPressed: _busy ? null : _takeBack,
        child: const Text('Take back'),
      ),
    ),
  );
}

/// Asks first, and then leaves the page of this friend.
Future<void> removeFriend(
  BuildContext context,
  AppController app,
  Friend friend,
) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Remove ${friend.name}?'),
      content: const Text(
        'You no longer see each other\'s sessions or live drives. What was '
        'downloaded stays. To be friends again, one of you sends a request.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (sure != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final problem = await app.sync!.removeFriend(friend.id);
  if (problem != null) return say(messenger, problem);
  if (context.mounted) Navigator.pop(context);
}

/// The user's own code, and a place to type someone else's.
class AddFriendScreen extends StatefulWidget {
  const AddFriendScreen(this.app, {super.key});

  final AppController app;

  @override
  State<AddFriendScreen> createState() => _AddFriendScreenState();
}

class _AddFriendScreenState extends State<AddFriendScreen> {
  static const _length = 8;

  final _code = TextEditingController();
  final _focus = FocusNode();
  FoundPerson? _person;
  String? _problem;
  bool _busy = false;
  String _asked = '';

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    _code.addListener(_typed);
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed() {
    final code = _code.text;
    if (code == _asked) return;
    setState(() {
      _asked = code;
      _person = null;
      _problem = null;
    });
    if (code.length == _length) _find(code);
  }

  Future<void> _find(String code) async {
    final (person, problem) = await app.sync!.findPerson(code);
    // Something else was typed in the meantime.
    if (!mounted || code != _code.text) return;
    setState(() {
      _person = person;
      _problem = problem;
    });
    if (person != null) _focus.unfocus();
  }

  Future<void> _ask() async {
    final person = _person!, sync = app.sync!;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await sync.askFriend(_code.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) return say(messenger, problem);
    say(
      messenger,
      sync.friends.current.any((f) => f.id == person.id)
          ? 'You and ${person.name} are friends now.'
          : 'Sent. ${person.name} finds it in the Friends tab.',
    );
    Navigator.pop(context);
  }

  void _send(String code) => SharePlus.instance.share(
    ShareParams(
      text:
          'Be my friend in KarTommy: Friends, then Add a friend.\n'
          'My code: $code',
      // Where a tablet shows the list of apps.
      sharePositionOrigin: const Rect.fromLTWH(20, 80, 200, 80),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final person = _person, code = app.sync!.friends.code;
    final can = switch (person?.tie) {
      Tie.none || Tie.received => true,
      _ => false,
    };
    return ListPage(
      app: app,
      title: 'Add a friend',
      bottom: FilledButton(
        onPressed: can && !_busy ? _ask : null,
        child: Text(
          person?.tie == Tie.received ? 'Accept' : 'Send friend request',
        ),
      ),
      body: (context, padding) => ListView(
        padding: padding,
        children: [
          const Text('Type the code of your friend.', style: Kt.label),
          const SizedBox(height: 12),
          CodeBoxes(
            _code,
            focus: _focus,
            length: _length,
            label: 'Code of your friend',
            autofocus: false,
          ),
          const SizedBox(height: 16),
          if (_problem case final problem?)
            Text(problem, style: Kt.label.copyWith(color: Kt.danger))
          else if (person == null && _code.text.length == _length)
            const Text('Looking for your friend…', style: Kt.label),
          if (person != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        DriverButton(app, person.id, person.name),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            person.name,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(switch (person.tie) {
                      Tie.me => 'This is your own code.',
                      Tie.friends => 'You are friends already.',
                      Tie.sent => 'You asked already. There is no answer yet.',
                      Tie.received =>
                        '${person.name} sent you a request. $_whatFriendsSee',
                      Tie.none => _whatFriendsSee,
                    }, style: Kt.label),
                  ],
                ),
              ),
            ),
          if (code != null) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Your own code', style: Kt.label),
                          FittedBox(
                            child: SelectableText(
                              code,
                              style: Kt.time(
                                34,
                                color: Kt.slow,
                              ).copyWith(letterSpacing: 3),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () => _send(code),
                      icon: const Icon(Icons.ios_share, size: 20),
                      label: const Text('Send'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
