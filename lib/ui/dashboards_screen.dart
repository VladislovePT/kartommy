import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/live_style.dart';
import 'dashboard_preview.dart';
import 'pages.dart';
import 'plain_dashboard.dart';
import 'theme.dart';

/// Which dashboards a double tap in live timing goes through, and their order.
class DashboardsScreen extends StatefulWidget {
  const DashboardsScreen(this.app, {super.key});

  final AppController app;

  @override
  State<DashboardsScreen> createState() => _DashboardsScreenState();
}

class _DashboardsScreenState extends State<DashboardsScreen> {
  final _drive = PreviewDrive();

  @override
  void dispose() {
    _drive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListPage(
    title: 'Dashboards',
    body: (context, padding) => ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        final app = widget.app, dashboards = app.dashboards;
        final on = dashboards.on;
        return ReorderableListView.builder(
          padding: padding,
          buildDefaultDragHandles: false,
          header: const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'Double tap the screen in live timing for the next one. Drag '
              'them into your order, and switch off those you do not need.',
              style: Kt.label,
            ),
          ),
          proxyDecorator: (child, _, _) =>
              Material(type: MaterialType.transparency, child: child),
          onReorderItem: (from, to) =>
              app.setDashboards(dashboards.move(from, to)),
          itemCount: dashboards.all.length,
          itemBuilder: (context, i) {
            final style = dashboards.all[i];
            return Padding(
              key: ValueKey(style),
              padding: const EdgeInsets.only(bottom: 10),
              child: _Item(
                index: i,
                style: style,
                place: on.indexOf(style) + 1,
                preview: DashboardPreview(
                  _drive,
                  style,
                  upright: app.liveUpright,
                ),
                // One has to be left.
                onChanged: on.length == 1 && on.single == style
                    ? null
                    : (v) => app.setDashboards(dashboards.turn(style, on: v)),
              ),
            );
          },
        );
      },
    ),
  );
}

class _Item extends StatelessWidget {
  const _Item({
    required this.index,
    required this.style,
    required this.place,
    required this.preview,
    required this.onChanged,
  });

  final int index;
  final LiveStyle style;

  /// From 1 among those that are on, 0 when off.
  final int place;
  final Widget preview;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Center(
              child: Opacity(opacity: place > 0 ? 1 : 0.35, child: preview),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place > 0 ? '$place' : 'Off',
                  style: Kt.time(20, color: place > 0 ? Kt.slow : Kt.muted),
                ),
                Text(style.title, style: const TextStyle(fontSize: 16)),
                Semantics(
                  label: style.title,
                  child: Switch(value: place > 0, onChanged: onChanged),
                ),
              ],
            ),
          ),
          ReorderableDragStartListener(
            index: index,
            child: const Tooltip(
              message: 'Drag to move',
              // Would otherwise wait for a long press on the handle.
              triggerMode: TooltipTriggerMode.manual,
              child: SizedBox(
                width: 44,
                height: 72,
                child: Icon(Icons.drag_handle, color: Kt.muted),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
