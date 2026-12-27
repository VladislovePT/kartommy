import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../live/team_message.dart';
import 'message_view.dart';
import 'pages.dart';
import 'theme.dart';

/// The messages that the user can send to a driver with one tap.
class MessagesScreen extends StatelessWidget {
  const MessagesScreen(this.app, {super.key});

  final AppController app;

  Future<void> _edit(
    BuildContext context,
    TeamMessage? old, {
    required bool urgent,
  }) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => MessageEditScreen(
        title: old == null ? 'New message' : 'Change message',
        button: 'Save',
        message: old ?? TeamMessage('', '', urgent: urgent),
        onDone: (m) => app.setPremade(old, m),
        onDelete: old == null ? null : () => app.setPremade(old, null),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListPage(
    title: 'Team messages',
    body: (context, padding) => ListenableBuilder(
      listenable: app,
      builder: (context, _) => ListView(
        padding: padding,
        children: [
          const Text(
            'Ready to send with one tap while you watch a teammate drive in an '
            'event. They fill the screen of the driver.',
            style: Kt.label,
          ),
          for (final urgent in [false, true]) ...[
            const SizedBox(height: 22),
            _Heading(urgent: urgent),
            const SizedBox(height: 10),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final m in app.premade(urgent: urgent)) ...[
                    ListTile(
                      title: Text(m.title),
                      subtitle: m.text.isEmpty ? null : Text(m.text),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _edit(context, m, urgent: urgent),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                  ],
                  ListTile(
                    leading: const Icon(Icons.add),
                    title: Text(
                      urgent ? 'Add urgent message' : 'Add normal message',
                    ),
                    onTap: () => _edit(context, null, urgent: urgent),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.urgent});

  final bool urgent;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      MessageDot(urgent: urgent, size: 16),
      const SizedBox(width: 8),
      Text(
        urgent ? 'Urgent' : 'Normal',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          urgent ? 'Flashes red for 5 seconds' : 'Yellow for 3 seconds',
          style: Kt.label,
        ),
      ),
    ],
  );
}

/// Writes a message, with a preview of what the driver sees.
class MessageEditScreen extends StatefulWidget {
  const MessageEditScreen({
    super.key,
    required this.title,
    required this.button,
    required this.message,
    required this.onDone,
    this.onDelete,
  });

  final String title, button;

  /// What to start with.
  final TeamMessage message;
  final ValueChanged<TeamMessage> onDone;
  final VoidCallback? onDelete;

  @override
  State<MessageEditScreen> createState() => _MessageEditScreenState();
}

class _MessageEditScreenState extends State<MessageEditScreen> {
  late final _title = TextEditingController(text: widget.message.title);
  late final _text = TextEditingController(text: widget.message.text);
  late bool _urgent = widget.message.urgent;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  static String _tidy(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');

  TeamMessage get _message =>
      TeamMessage(_tidy(_title.text), _tidy(_text.text), urgent: _urgent);

  void _done(VoidCallback action) {
    Navigator.pop(context);
    action();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_title, _text]),
    builder: (context, _) {
      final message = _message;
      final problem = TeamMessage.problemWith(message.title);
      return ListPage(
        title: widget.title,
        actions: [
          if (widget.onDelete case final delete?)
            IconButton(
              tooltip: 'Delete message',
              onPressed: () => _done(delete),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
        bottom: FilledButton(
          onPressed: message.title.isEmpty || problem != null
              ? null
              : () => _done(() => widget.onDone(message)),
          child: Text(widget.button),
        ),
        body: (context, padding) => ListView(
          padding: padding,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: AspectRatio(
                aspectRatio: 19 / 9,
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  removeBottom: true,
                  child: MessageView(
                    message.title.isEmpty
                        ? TeamMessage('Title', message.text, urgent: _urgent)
                        : message,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Normal, 3 s')),
                ButtonSegment(value: true, label: Text('Urgent, 5 s')),
              ],
              selected: {_urgent},
              onSelectionChanged: (s) => setState(() => _urgent = s.single),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  children: [
                    TextField(
                      controller: _title,
                      maxLength: TeamMessage.maxTitle,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Title',
                        hintText: 'One or two words',
                        errorText: problem,
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _text,
                      maxLength: TeamMessage.maxText,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Message below it',
                        hintText: 'Can stay empty',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Asks what to tell the driver. One tap on a message is enough.
Future<TeamMessage?> chooseMessage(
  BuildContext context,
  AppController app, {
  required String to,
}) async {
  final navigator = Navigator.of(context);
  var write = false;
  final chosen = await showModalBottomSheet<TeamMessage>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
        children: [
          Text('Tell $to', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('One tap sends it.', style: Kt.label),
          for (final urgent in [true, false])
            if (app.premade(urgent: urgent) case final all
                when all.isNotEmpty) ...[
              const SizedBox(height: 16),
              _Heading(urgent: urgent),
              for (final m in all) ...[
                const SizedBox(height: 8),
                _Choice(m, onTap: () => Navigator.pop(context, m)),
              ],
            ],
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () {
              write = true;
              Navigator.pop(context);
            },
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Write a message'),
          ),
        ],
      ),
    ),
  );
  if (!write) return chosen;
  TeamMessage? written;
  await navigator.push<void>(
    MaterialPageRoute(
      builder: (_) => MessageEditScreen(
        title: 'Message $to',
        button: 'Send',
        message: const TeamMessage('', ''),
        onDone: (m) => written = m,
      ),
    ),
  );
  return written;
}

class _Choice extends StatelessWidget {
  const _Choice(this.message, {required this.onTap});

  final TeamMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = message.urgent ? Colors.white : Colors.black;
    return Material(
      color: message.urgent ? MessageView.red : Kt.slow,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message.title.toUpperCase(),
                style: Kt.time(28, color: color),
              ),
              if (message.text.isNotEmpty)
                Text(
                  message.text,
                  style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
