import 'package:material_ui/material_ui.dart';

abstract final class TocoTheme {
  static const _red = Color(0xFFA51E20);
  static const _gold = Color(0xFF805500);
  static const _ink = Color(0xFF252021);

  static final ThemeData light = ThemeData(
    useMaterial3: true,
    visualDensity: VisualDensity.standard,
    colorScheme: ColorScheme.fromSeed(seedColor: _red).copyWith(
      primary: _red,
      onPrimary: Colors.white,
      secondary: _gold,
      onSecondary: Colors.white,
      surface: Colors.white,
      onSurface: _ink,
    ),
    scaffoldBackgroundColor: Colors.white,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(fontWeight: FontWeight.w700, height: 1.25),
      bodyLarge: TextStyle(fontSize: 18, height: 1.5),
      labelLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      ),
    ),
  );
}
