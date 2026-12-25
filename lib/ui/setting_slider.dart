import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A slider with its name before it and its value after it.
class SettingSlider extends StatelessWidget {
  const SettingSlider({
    super.key,
    required this.label,
    required this.value,
    required this.range,
    required this.step,
    required this.text,
    required this.onChanged,
    required this.onDone,
  });

  final String label;
  final double value, step;
  final (double, double) range;
  final String Function(double) text;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 72, child: Text(label, style: Kt.label)),
      Expanded(
        child: Semantics(
          label: label,
          child: Slider(
            value: value,
            min: range.$1,
            max: range.$2,
            semanticFormatterCallback: text,
            onChanged: (v) => onChanged(
              ((v / step).round() * step).clamp(range.$1, range.$2),
            ),
            onChangeEnd: (_) => onDone(),
          ),
        ),
      ),
      SizedBox(
        width: 72,
        child: Text(
          text(value),
          textAlign: TextAlign.end,
          style: const TextStyle(fontFeatures: Kt.digits),
        ),
      ),
    ],
  );
}
