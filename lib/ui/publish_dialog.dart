import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';

/// Asks who drove before laps go on the leaderboard. A recording may come from
/// a friend's file.
class PublishDialog extends StatefulWidget {
  const PublishDialog(this.name, {super.key});

  /// What friends call the user.
  final String name;

  /// Null when the user changed their mind; the driver in it is null when it
  /// was the user.
  static Future<({String? driver})?> show(
    BuildContext context,
    AppController app,
  ) => showDialog<({String? driver})>(
    context: context,
    builder: (_) => PublishDialog(app.sync?.friends.myName ?? ''),
  );

  @override
  State<PublishDialog> createState() => _PublishDialogState();
}

class _PublishDialogState extends State<PublishDialog> {
  late final _text = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _publish() {
    final name = _text.text.trim();
    Navigator.pop(context, (
      driver: name.isEmpty || name == widget.name ? null : name,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Put the laps on the leaderboard?'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Everyone on your server can see the time, line and speed of laps '
          'that make the top 20. The rest of the session stays private.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Who drove?'),
          onSubmitted: (_) => _publish(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _publish, child: const Text('Publish')),
    ],
  );
}
