import 'package:material_ui/material_ui.dart';

/// Timing-screen colours: purple is the best overall, green a personal gain,
/// yellow slower.
abstract final class Kt {
  static const background = Color(0xFF0B0D10);
  static const panel = Color(0xFF171B21);
  static const line = Color(0xFF2B323C);
  static const text = Color(0xFFF4F6F8);
  static const muted = Color(0xFFBFC8D3);
  static const best = Color(0xFFCB8CFF);
  static const good = Color(0xFF3DDC84);
  static const slow = Color(0xFFFFD23F);
  static const danger = Color(0xFFFF5D5D);
  static const release = Color(0xFF4DA3FF);

  /// Losing a little time.
  static const losing = Color(0xFFFFA24A);

  /// Cards, on a photo or on glass.
  static const card = Color(0x8C161C24);
  static const cardLine = Color(0x29FFFFFF);

  /// Menus and dialogs, which have to cover what is behind them.
  static const raised = Color(0xF51B222B);

  /// Digits that all have the same width, so running times do not jitter.
  static const digits = [FontFeature.tabularFigures()];

  static TextStyle time(double size, {Color color = text}) => TextStyle(
    fontFamily: 'Barlow Semi Condensed',
    fontSize: size,
    height: 1.05,
    color: color,
    fontWeight: FontWeight.w700,
    fontFeatures: digits,
  );

  static const label = TextStyle(color: muted, fontSize: 15, height: 1.3);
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
  const rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(24)),
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Barlow');
  // Barlow comes in 500 and up, which also reads better on glass.
  TextStyle? weight(TextStyle? s, FontWeight w) =>
      s?.copyWith(fontWeight: w, letterSpacing: 0);
  final t = base.textTheme;
  final text = t.copyWith(
    titleLarge: weight(t.titleLarge, FontWeight.w700),
    titleMedium: weight(t.titleMedium, FontWeight.w700)?.copyWith(fontSize: 18),
    bodyLarge: weight(t.bodyLarge, FontWeight.w600)?.copyWith(fontSize: 17),
    bodyMedium: weight(t.bodyMedium, FontWeight.w500)?.copyWith(fontSize: 15),
    labelLarge: weight(t.labelLarge, FontWeight.w600)?.copyWith(fontSize: 15),
  );
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: Kt.background,
    cardTheme: const CardThemeData(
      color: Kt.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(22)),
        side: BorderSide(color: Kt.cardLine),
      ),
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: text.bodyLarge?.copyWith(color: Kt.text),
      subtitleTextStyle: text.bodyMedium?.copyWith(color: Kt.muted),
      iconColor: Kt.muted,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Kt.raised,
      shape: rounded,
      textStyle: text.bodyLarge?.copyWith(color: Kt.text),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Kt.raised,
      shape: rounded,
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Kt.raised),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: rounded,
    ),
    dividerTheme: const DividerThemeData(color: Kt.cardLine),
    sliderTheme: const SliderThemeData(inactiveTrackColor: Kt.cardLine),
    chipTheme: ChipThemeData(
      backgroundColor: Kt.card,
      selectedColor: const Color(0x33FFFFFF),
      side: const BorderSide(color: Kt.cardLine),
      shape: const StadiumBorder(),
      labelStyle: text.labelLarge?.copyWith(color: Kt.text),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        shape: const StadiumBorder(),
        textStyle: text.labelLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        foregroundColor: Kt.text,
        backgroundColor: Kt.card,
        shape: const StadiumBorder(),
        side: const BorderSide(color: Kt.cardLine),
        textStyle: text.labelLarge?.copyWith(fontSize: 17),
      ),
    ),
  );
}
