import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/simulator.dart';
import '../core/track.dart';
import 'theme.dart';
import 'track_edit_screen.dart';

/// Pops with a record holding the chosen track, or nothing when dismissed.
class TracksScreen extends StatelessWidget {
  const TracksScreen(this.app, {super.key});

  final AppController app;

  Future<void> _edit(BuildContext context, [Track? track]) =>
      Navigator.push<void>(
          context,
          MaterialPageRoute(
              builder: (_) => TrackEditScreen(app, track: track)));

  Future<void> _delete(BuildContext context, Track track) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${track.name}?'),
        content: const Text('Sessions you recorded there keep their laps.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (yes ?? false) await app.deleteTrack(track);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Tracks')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(context),
          icon: const Icon(Icons.add),
          label: const Text('New track'),
        ),
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              if (app.tracks.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                      'No tracks yet. Add one here, or record a session without '
                      'a track and draw the lines on it afterwards.'),
                ),
              for (final t in app.tracks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      title: Text(t.name),
                      subtitle: Text(t.sectors.isEmpty
                          ? 'No sectors'
                          : '${t.sectors.length + 1} sectors'),
                      leading: Icon(
                          app.selectedTrack?.id == t.id
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                          color: Kt.slow),
                      trailing: t.id == KartSimulator.track.id
                          ? null
                          : PopupMenuButton<void>(
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                    onTap: () => _edit(context, t),
                                    child: const Text('Edit')),
                                PopupMenuItem(
                                    onTap: () => _delete(context, t),
                                    child: const Text('Delete')),
                              ],
                            ),
                      onTap: () {
                        app.selectTrack(t);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ),
              if (app.selectedTrack != null)
                TextButton(
                  onPressed: () {
                    app.selectTrack(null);
                    Navigator.pop(context);
                  },
                  child: const Text('Record without a track'),
                ),
            ],
          ),
        ),
      );
}
