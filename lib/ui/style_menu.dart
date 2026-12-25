import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/map_style.dart';
import 'glass.dart';
import 'visual_screen.dart';
import 'theme.dart';

/// Chooses how laps are shown. One choice for every screen that compares laps.
class StyleMenu extends StatelessWidget {
  const StyleMenu(this.app, {super.key, required this.onChosen});

  final AppController app;
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context) {
    final chosen = app.compareStyle;
    return GlassMenu<VoidCallback>(
      icon: Icons.layers_outlined,
      tooltip: 'Style',
      onSelected: (action) => action(),
      items: (_) => [
        for (final (style, icon, name) in const [
          (
            CompareStyle.satellite,
            Icons.satellite_alt_outlined,
            'Satellite photo',
          ),
          (CompareStyle.lights, Icons.lightbulb_outline, 'Lights'),
          (CompareStyle.street, Icons.map_outlined, 'Street map'),
        ])
          PopupMenuItem(
            value: () {
              app.setCompareStyle(style);
              onChosen();
            },
            child: Row(
              children: [
                Icon(icon, color: style == chosen ? Kt.slow : Kt.muted),
                const SizedBox(width: 14),
                Text(
                  name,
                  style: TextStyle(color: style == chosen ? Kt.slow : Kt.text),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => VisualScreen(app)),
          ),
          child: const Row(
            children: [
              Icon(Icons.tune, color: Kt.muted),
              SizedBox(width: 14),
              Text('Visual settings'),
            ],
          ),
        ),
      ],
    );
  }
}
