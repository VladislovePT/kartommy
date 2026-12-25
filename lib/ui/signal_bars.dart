import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// How well the phone hears a device.
enum Signal {
  unknown(0, 'Signal unknown', Kt.muted),
  weak(1, 'Weak signal', Kt.danger),
  fair(2, 'Fair signal', Kt.slow),
  good(3, 'Good signal', Kt.good),
  strong(4, 'Strong signal', Kt.good);

  const Signal(this.bars, this.words, this.color);

  final int bars;
  final String words;
  final Color color;

  /// [dbm] is about -45 next to the phone and -90 at the limit.
  static Signal of(double? dbm) => switch (dbm) {
    null => unknown,
    >= -60 => strong,
    >= -72 => good,
    >= -84 => fair,
    _ => weak,
  };
}

/// Four bars, like those for the phone network.
class SignalBars extends StatelessWidget {
  const SignalBars(this.signal, {super.key});

  final Signal signal;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (var i = 1; i <= 4; i++)
        Container(
          width: 5,
          height: 4 + 4.5 * i,
          margin: const EdgeInsets.only(left: 3),
          decoration: BoxDecoration(
            color: i <= signal.bars ? signal.color : Kt.line,
            borderRadius: BorderRadius.circular(1.5),
          ),
        ),
    ],
  );
}
