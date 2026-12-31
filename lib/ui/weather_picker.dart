import 'package:material_ui/material_ui.dart';

import '../core/weather.dart';
import 'theme.dart';

IconData weatherIcon(Weather weather) => switch (weather) {
  Weather.clear => Icons.wb_sunny_rounded,
  Weather.wet => Icons.water_drop_rounded,
};

const wetColor = Color(0xFF6FC3FF);

/// A row to say whether the track is clear or wet. Nothing is chosen while
/// [weather] is null.
class WeatherTile extends StatelessWidget {
  const WeatherTile(this.weather, {super.key, required this.onChanged});

  final Weather? weather;
  final ValueChanged<Weather> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(
      weatherIcon(weather ?? Weather.clear),
      color: switch (weather) {
        null => Kt.muted,
        Weather.clear => Kt.slow,
        Weather.wet => wetColor,
      },
    ),
    title: Text(weather == null ? 'Weather not set' : 'Weather'),
    trailing: SegmentedButton<Weather>(
      showSelectedIcon: false,
      emptySelectionAllowed: weather == null,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        side: WidgetStatePropertyAll(BorderSide(color: Kt.cardLine)),
      ),
      segments: [
        for (final w in Weather.values)
          ButtonSegment(value: w, label: Text(w.label)),
      ],
      selected: {?weather},
      onSelectionChanged: (chosen) => onChanged(chosen.first),
    ),
  );
}
