import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../live_session.dart';
import 'about_screen.dart';
import 'backup_screen.dart';
import 'brake_zones.dart';
import 'dashboards_screen.dart';
import 'messages_screen.dart';
import 'pages.dart';
import 'pit_parts.dart' show PitDetectTile;
import 'setting_slider.dart';
import 'sync_screen.dart';
import 'theme.dart';
import 'visual_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen(this.app, {super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => ListPage(
    title: 'Settings',
    body: (context, padding) => ListenableBuilder(
      listenable: Listenable.merge([app, app.updater]),
      builder: (context, _) => ListView(
        padding: padding,
        children: [
          Text('Live timing', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Screen rotation'),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.stay_current_landscape),
                          label: Text('Landscape'),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.stay_current_portrait),
                          label: Text('Portrait'),
                        ),
                      ],
                      selected: {app.liveUpright},
                      onSelectionChanged: (s) => app.setLiveUpright(s.single),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'How live timing starts. The rotate button there turns it '
                    'for that session.',
                    style: Kt.label,
                  ),
                  const SizedBox(height: 18),
                  const Text('Compare with your best lap'),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<DeltaTarget>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: DeltaTarget.session,
                          label: Text('This session'),
                        ),
                        ButtonSegment(
                          value: DeltaTarget.ever,
                          label: Text('Ever'),
                        ),
                      ],
                      selected: {app.target},
                      onSelectionChanged: (s) => app.setTarget(s.single),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text('Ghost kart'),
                  SettingSlider(
                    label: 'Head start',
                    value: app.ghostLeadMs.toDouble(),
                    range: (0, AppController.maxGhostLeadMs.toDouble()),
                    step: 50,
                    text: (v) => '${v.round()} ms',
                    onChanged: (v) => app.setGhostLead(v.round(), save: false),
                    onDone: () => app.setGhostLead(app.ghostLeadMs),
                  ),
                  const Text(
                    'The ghost button in live timing shows your best lap '
                    'driving in front of you.',
                    style: Kt.label,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          PitDetectTile(app),
          const SizedBox(height: 10),
          _Section(
            icon: Icons.dashboard_outlined,
            title: 'Dashboards',
            subtitle: 'Which ones you use, and their order',
            page: () => DashboardsScreen(app),
          ),
          const SizedBox(height: 24),
          Text('Tracks', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          AssistanceTile(app),
          const SizedBox(height: 24),
          Text('App', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          if (app.sync case final sync?) ...[
            SyncTile(sync),
            const SizedBox(height: 10),
          ],
          _Section(
            icon: Icons.save_outlined,
            title: 'Backup',
            subtitle: 'Save, restore, or import from RaceChrono',
            page: () => BackupScreen(app),
          ),
          const SizedBox(height: 10),
          _Section(
            icon: Icons.campaign_outlined,
            title: 'Team messages',
            subtitle: 'What you can tell the driver with one tap',
            page: () => MessagesScreen(app),
          ),
          const SizedBox(height: 10),
          _Section(
            icon: Icons.palette_outlined,
            title: 'Visual',
            subtitle: 'Lines, karts, magnifier and glass',
            page: () => VisualScreen(app),
          ),
          const SizedBox(height: 10),
          _Section(
            icon: Icons.info_outline,
            title: 'About',
            subtitle: switch (app.updater) {
              final updater? when updater.release != null =>
                'Version ${updater.release!.version} is ready to download',
              final updater? => 'Version ${updater.installed} and updates',
              _ => 'What KarTommy is',
            },
            page: () => AboutScreen(app),
          ),
        ],
      ),
    ),
  );
}

/// Leads to a page with more settings.
class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.page,
  });

  final IconData icon;
  final String title, subtitle;
  final Widget Function() page;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => page()),
      ),
    ),
  );
}
