import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/store.dart';
import 'storage.dart';
import 'theme.dart';

enum DeleteFrom { cloud, phone, everywhere }

/// Asks where a session of the user should be deleted.
class DeleteDialog extends StatelessWidget {
  const DeleteDialog._(this.app, this.session);

  final AppController app;
  final SessionInfo session;

  /// Null when it stays.
  static Future<DeleteFrom?> show(
    BuildContext context,
    AppController app,
    SessionInfo session,
  ) => showDialog<DeleteFrom>(
    context: context,
    builder: (_) => DeleteDialog._(app, session),
  );

  @override
  Widget build(BuildContext context) {
    final cloud = app.sync?.cloud?.sizes[session.id];
    final here = app.sizeHere(session);
    final seen = session.shared || session.published != null;
    Widget choice(
      DeleteFrom? from,
      IconData icon,
      String title,
      String? text, {
      Color? color,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: Icon(icon, color: color),
      title: Text(title, style: TextStyle(color: color)),
      subtitle: text == null ? null : Text(text),
      onTap: () => Navigator.pop(context, from),
    );

    return SimpleDialog(
      title: const Text('Delete this session?'),
      children: [
        if (cloud != null && app.canChooseCloud(session))
          choice(
            DeleteFrom.cloud,
            Icons.cloud_off_outlined,
            'From the cloud',
            'Frees ${formatSize(cloud)} there. Stays on your phones that have '
                'it.${seen ? ' Friends no longer see it.' : ''}',
          ),
        if (here != null && app.canLeaveInCloud(session))
          choice(
            DeleteFrom.phone,
            Icons.mobile_off_outlined,
            'From this phone',
            'Frees ${formatSize(here)} here. You can download it again.',
          ),
        choice(
          DeleteFrom.everywhere,
          Icons.delete_forever_outlined,
          'Everywhere',
          'The recording cannot be brought back.',
          color: Kt.danger,
        ),
        choice(null, Icons.close, 'Cancel', null),
      ],
    );
  }
}
