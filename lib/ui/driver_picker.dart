import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../sync/transfers.dart';
import 'theme.dart';

/// Asks who drives on, while recording.
Future<void> chooseDriver(BuildContext context, AppController app) async {
  final now = app.liveDriver;
  final choice = await showModalBottomSheet<({Person? person})>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      Widget option(String name, Person? person) => ListTile(
        minTileHeight: 60,
        leading: Icon(
          person?.id == now?.id ? Icons.check_circle : Icons.circle_outlined,
          color: Kt.slow,
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: () => Navigator.pop(context, (person: person)),
      );
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
              child: Text(
                'Who drives now?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'The recording goes on as a new session. Friends accept '
                'theirs afterwards, in their own app.',
                style: Kt.label,
              ),
            ),
            option('You', null),
            for (final f in app.sync!.friends.people)
              option(f.name, (id: f.id, name: f.name)),
          ],
        ),
      );
    },
  );
  if (choice != null) await app.changeDriver(choice.person);
}
