import 'package:material_ui/material_ui.dart';

/// Timing-screen colours: purple is the best overall, green a personal gain,
/// yellow slower.
abstract final class Kt {
  static const background = Color(0xFF0B0D10);
  static const panel = Color(0xFF171B21);
  static const line = Color(0xFF2B323C);
  static const text = Color(0xFFF4F6F8);
  static const muted = Color(0xFF9AA5B4);
  static const best = Color(0xFFCB8CFF);
  static const good = Color(0xFF3DDC84);
  static const slow = Color(0xFFFFD23F);
  static const danger = Color(0xFFFF5D5D);

  /// Digits that all have the same width, so running times do not jitter.
  static const digits = [FontFeature.tabularFigures()];

  static TextStyle time(double size, {Color color = text}) => TextStyle(
        fontSize: size,
        height: 1.05,
        color: color,
        fontWeight: FontWeight.w700,
        fontFeatures: digits,
      );

  static const label = TextStyle(color: muted, fontSize: 14);
}

ThemeData karTommyTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Kt.slow,
    brightness: Brightness.dark,
    primary: Kt.slow,
    onPrimary: Colors.black,
    surface: Kt.background,
    onSurface: Kt.text,
    error: Kt.danger,
  );
  final button = ThemeData(brightness: Brightness.dark).textTheme.labelLarge!;
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Kt.background,
    appBarTheme: const AppBarTheme(
        backgroundColor: Kt.background, scrolledUnderElevation: 0),
    cardTheme: const CardThemeData(
      color: Kt.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: button.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48))),
  );
}
