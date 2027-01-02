import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/team_event.dart';
import 'code_boxes.dart';
import 'event_edit_screen.dart';
import 'event_parts.dart';
import 'event_screen.dart';
import 'pages.dart';
import 'profile_screen.dart' show count;
import 'theme.dart';

/// Joins the team of an event with its code.
class JoinScreen extends StatefulWidget {
  const JoinScreen(this.app, {super.key});

  final AppController app;

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  static const _length = 6;

  final _code = TextEditingController();
  final _focus = FocusNode();
  EventPreview? _event;
  String? _problem;
  bool _share = true, _busy = false;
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
    if (code == _asked) return setState(() {});
    setState(() {
      _asked = code;
      _event = null;
      _problem = null;
    });
    if (code.length == _length) _find(code);
  }

  Future<void> _find(String code) async {
    final (event, problem) = await app.sync!.findEvent(code);
    // Something else was typed in the meantime.
    if (!mounted || code != _code.text) return;
    setState(() {
      _event = event;
      _problem = problem;
    });
    if (event != null) _focus.unfocus();
  }

  Future<void> _join() async {
    final event = _event!, messenger = ScaffoldMessenger.of(context);
    if (!event.joined) {
      setState(() => _busy = true);
      final problem = await app.sync!.joinEvent(
        event.id,
        _code.text,
        shares: _share,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      if (problem != null) return say(messenger, problem);
    }
    await Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute(builder: (_) => EventScreen(app, event.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    return ListPage(
      app: app,
      title: 'Join a team',
      bottom: FilledButton(
        onPressed: event == null || _busy ? null : _join,
        child: Text(
          event?.joined ?? false ? 'Open the event' : 'Join the team',
        ),
      ),
      body: (context, padding) => ListView(
        padding: padding,
        children: [
          const Text(
            'Type the code that your teammate sent you.',
            style: Kt.label,
          ),
          const SizedBox(height: 12),
          CodeBoxes(_code, focus: _focus, length: _length, label: 'Team code'),
          const SizedBox(height: 16),
          if (_problem case final problem?)
            Text(problem, style: Kt.label.copyWith(color: Kt.danger))
          else if (event == null && _code.text.length == _length)
            const Text('Looking for the event…', style: Kt.label),
          if (event != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${event.kind.label}\n'
                      '${formatPlace(event.track, event.kart)}\n'
                      '${formatStart(event.at)}',
                      style: Kt.label,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Avatar(event.captain, id: event.captain, size: 34),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Team of ${event.captain}, '
                            '${count(event.people, 'person', 'people')}',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (!event.joined)
              ShareSwitch(
                value: _share,
                bestUs: app.bestFor(event.track, event.kart),
                onChanged: (on) => setState(() => _share = on),
              ),
          ],
        ],
      ),
    );
  }
}
