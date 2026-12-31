import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/kart.dart';
import '../core/track.dart';
import 'theme.dart';

/// Asks which kart was or will be driven. Null when nothing was chosen; the
/// name in it is null for "not set".
Future<({String? name})?> chooseKart(
  BuildContext context,
  AppController app, {
  required Track? track,
  required String? current,
}) async {
  final choice = await showModalBottomSheet<({String? name, bool other})>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      Widget option(IconData icon, String text, String? name, bool other) =>
          ListTile(
            leading: Icon(icon, color: Kt.slow),
            title: Text(text),
            onTap: () => Navigator.pop(context, (name: name, other: other)),
          );
      IconData mark(String? name) =>
          sameKart(name, current) ? Icons.check_circle : Icons.circle_outlined;
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Which kart?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final name in app.kartsAt(track, also: current))
              option(mark(name), name, name, false),
            option(Icons.add, 'Another kart', null, true),
            option(mark(null), 'Not set', null, false),
          ],
        ),
      );
    },
  );
  if (choice == null) return null;
  if (!choice.other) return (name: choice.name);
  if (!context.mounted) return null;
  final typed = await showDialog<String>(
    context: context,
    builder: (_) => const _KartDialog(),
  );
  final name = tidyKart(typed);
  if (name == null) return null;
  // Spelled as before when it is a known one.
  final known = app.kartsAt(track, also: current);
  return (name: known.where((k) => sameKart(k, name)).firstOrNull ?? name);
}

/// Asks which of [karts] to look at.
Future<String?> pickKart(
  BuildContext context,
  List<String> karts,
  String? current,
) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            'Which kart?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final name in karts)
          ListTile(
            leading: Icon(
              sameKart(name, current)
                  ? Icons.check_circle
                  : Icons.circle_outlined,
              color: Kt.slow,
            ),
            title: Text(name),
            onTap: () => Navigator.pop(context, name),
          ),
      ],
    ),
  ),
);

class _KartDialog extends StatefulWidget {
  const _KartDialog();

  @override
  State<_KartDialog> createState() => _KartDialogState();
}

class _KartDialogState extends State<_KartDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (tidyKart(_text.text) != null) Navigator.pop(context, _text.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Another kart'),
    content: TextField(
      controller: _text,
      autofocus: true,
      maxLength: maxKartName,
      decoration: const InputDecoration(hintText: 'For example 200 cc'),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
