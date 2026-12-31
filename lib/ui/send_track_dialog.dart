import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/venues.dart';
import 'theme.dart';

/// Asks for a text and does something with it on the server. Stays open with
/// the reason when that does not work. Pops with true when it did.
class TextActionDialog extends StatefulWidget {
  const TextActionDialog({
    super.key,
    required this.title,
    required this.text,
    required this.label,
    required this.action,
    required this.run,
  });

  /// Sends the user's version of [venue] in for a review.
  static Future<void> sendIn(
    BuildContext context,
    AppController app,
    Venue venue,
  ) => showDialog<bool>(
    context: context,
    builder: (_) => TextActionDialog(
      title: 'Send in for review?',
      text:
          'An admin looks at ${venue.name} and sees that it is from you. Once '
          'it is approved, everyone on your server can download it. You can go '
          'on using your own version until then.',
      label: 'What did you change? (optional)',
      action: 'Send in',
      run: (note) async {
        final (whole, problem) = app.wholeVersion(venue);
        if (whole == null) return problem;
        final sync = app.sync;
        if (sync == null) return 'Sign in to your server first.';
        return sync.sendTrack(whole, note);
      },
    ),
  );

  final String title, text, label, action;

  /// Returns what went wrong, for the user.
  final Future<String?> Function(String text) run;

  @override
  State<TextActionDialog> createState() => _TextActionDialogState();
}

class _TextActionDialogState extends State<TextActionDialog> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _busy = true);
    final problem = await widget.run(_text.text.trim());
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.text),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          maxLength: 500,
          maxLines: 4,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: widget.label,
            border: const OutlineInputBorder(),
          ),
        ),
        if (_problem case final problem?)
          Text(problem, style: const TextStyle(color: Kt.danger)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _busy ? null : _run,
        child: Text(_busy ? 'Sending…' : widget.action),
      ),
    ],
  );
}
