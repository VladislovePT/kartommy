import 'package:material_ui/material_ui.dart';

import '../core/session_type.dart';
import 'theme.dart';

/// The mark of a kind of session. Null is a race of an event that this phone
/// does not know.
class SessionTypeIcon extends StatelessWidget {
  const SessionTypeIcon(this.type, {super.key});

  final SessionType? type;

  @override
  Widget build(BuildContext context) => Icon(
    switch (type) {
      null => Icons.help_outline_rounded,
      SessionType.practice => Icons.fitness_center_rounded,
      SessionType.qualifying => Icons.timer_outlined,
      SessionType.sprint => Icons.sports_score_rounded,
      SessionType.stint => Icons.hourglass_bottom_rounded,
    },
    color: switch (type) {
      null || SessionType.practice => Kt.muted,
      SessionType.qualifying => Kt.release,
      SessionType.sprint => Kt.slow,
      SessionType.stint => Kt.losing,
    },
    semanticLabel: type?.label,
  );
}

/// Asks what a session was. Null when nothing was chosen.
Future<SessionType?> chooseSessionType(
  BuildContext context,
  SessionType? current,
) => showModalBottomSheet<SessionType>(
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
            'What kind of session?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final type in SessionType.values)
          ListTile(
            leading: SessionTypeIcon(type),
            title: Text(type.label),
            trailing: type == current
                ? const Icon(Icons.check_rounded, color: Kt.slow)
                : null,
            onTap: () => Navigator.pop(context, type),
          ),
      ],
    ),
  ),
);
