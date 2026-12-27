import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/live_style.dart';
import 'dashboard_preview.dart';
import 'pages.dart';
import 'plain_dashboard.dart';
import 'theme.dart';

/// The dashboards that live timing offers, in the user's order.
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

  void _openGallery() => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => DashboardGallery(widget.app, _drive)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app, dashboards = app.dashboards;
      final picked = dashboards.picked;
      final more = dashboards.others.isNotEmpty;
      return ListPage(
        title: 'Dashboards',
        bottom: more
            ? FilledButton.icon(
                onPressed: _openGallery,
                icon: const Icon(Icons.add),
                label: const Text('Add dashboard'),
              )
            : null,
        body: (context, padding) => ReorderableListView.builder(
          padding: padding,
          buildDefaultDragHandles: false,
          header: const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'Double tap the screen in live timing for the next one. Drag '
              'them into your order.',
              style: Kt.label,
            ),
          ),
          footer: more
              ? null
              : const Text(
                  'Every dashboard is in your list. You can add one that you '
                  'remove again.',
                  style: Kt.label,
                ),
          proxyDecorator: (child, _, _) =>
              Material(type: MaterialType.transparency, child: child),
          onReorderItem: (from, to) =>
              app.setDashboards(dashboards.move(from, to)),
          itemCount: picked.length,
          itemBuilder: (context, i) => Padding(
            key: ValueKey(picked[i]),
            padding: const EdgeInsets.only(bottom: 10),
            child: _Item(
              index: i,
              style: picked[i],
              preview: DashboardPreview(
                _drive,
                picked[i],
                upright: app.liveUpright,
              ),
              // One has to be left.
              onRemove: picked.length == 1
                  ? null
                  : () => app.setDashboards(dashboards.remove(picked[i])),
            ),
          ),
        ),
      );
    },
  );
}

class _Item extends StatelessWidget {
  const _Item({
    required this.index,
    required this.style,
    required this.preview,
    required this.onRemove,
  });

  final int index;
  final LiveStyle style;
  final Widget preview;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        children: [
          Expanded(flex: 3, child: Center(child: preview)),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${index + 1}', style: Kt.time(20, color: Kt.slow)),
                Text(style.title, style: const TextStyle(fontSize: 16)),
                IconButton(
                  tooltip: 'Remove ${style.title}',
                  onPressed: onRemove,
                  // In line with the text above.
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                  color: Kt.muted,
                  icon: const Icon(Icons.delete_outline),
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

/// All dashboards that are not in the user's list, to add with a tap.
class DashboardGallery extends StatefulWidget {
  const DashboardGallery(this.app, this.drive, {super.key});

  final AppController app;
  final PreviewDrive drive;

  @override
  State<DashboardGallery> createState() => _DashboardGalleryState();
}

class _DashboardGalleryState extends State<DashboardGallery> {
  /// Stays the same while the page is open, so that nothing moves under the
  /// finger and a second tap takes one out again.
  late final _styles = widget.app.dashboards.others;

  @override
  Widget build(BuildContext context) => ListPage(
    title: 'Add dashboard',
    body: (context, padding) => ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        final app = widget.app, dashboards = app.dashboards;
        final upright = app.liveUpright;
        return GridView.builder(
          padding: padding,
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: upright ? 190 : 300,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            // The preview, and two lines of text.
            mainAxisExtent:
                (upright ? 250 : 120) +
                MediaQuery.textScalerOf(context).scale(48),
          ),
          itemCount: _styles.length,
          itemBuilder: (context, i) {
            final style = _styles[i];
            final added = dashboards.picked.contains(style);
            return _Tile(
              title: style.title,
              added: added,
              preview: DashboardPreview(widget.drive, style, upright: upright),
              onTap: () => app.setDashboards(
                added ? dashboards.remove(style) : dashboards.add(style),
              ),
            );
          },
        );
      },
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.title,
    required this.added,
    required this.preview,
    required this.onTap,
  });

  final String title;
  final bool added;
  final Widget preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: added,
    child: Card(
      clipBehavior: Clip.antiAlias,
      shape: added
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: const BorderSide(color: Kt.slow, width: 2),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Expanded(child: Center(child: preview)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    added ? Icons.check_circle : Icons.add_circle_outline,
                    color: added ? Kt.slow : Kt.muted,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
