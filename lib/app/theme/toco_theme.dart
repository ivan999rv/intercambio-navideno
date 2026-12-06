import 'package:material_ui/material_ui.dart';

abstract final class TocoPalette {
  static const cherry = Color(0xFF961F2C);
  static const cherryDeep = Color(0xFF761723);
  static const cherrySoft = Color(0xFFF8E9EA);
  static const gold = Color(0xFFC6A15B);
  static const goldInk = Color(0xFF765923);
  static const goldSoft = Color(0xFFF7EFDE);
  static const ivory = Color(0xFFFAF8F4);
  static const white = Color(0xFFFFFFFF);
  static const ink = Color(0xFF302A28);
  static const muted = Color(0xFF706560);
  static const border = Color(0xFFE9E1D5);
  static const outline = Color(0xFF8B7C71);
  static const error = Color(0xFFA32635);
  static const success = Color(0xFF35634D);
  static const successSoft = Color(0xFFE9F2EB);
}

abstract final class TocoSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

abstract final class TocoRadius {
  static const control = 12.0;
  static const surface = 16.0;
  static const feature = 24.0;
}

abstract final class TocoMotion {
  static Duration durationOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 180);
}

abstract final class TocoTheme {
  static const _font = 'DM Sans';
  static const _cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(TocoRadius.surface)),
  );
  static const _buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(TocoRadius.control)),
  );

  static OutlineInputBorder _fieldBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: const BorderRadius.all(
          Radius.circular(TocoRadius.control),
        ),
        borderSide: BorderSide(color: color, width: width),
      );

  static final ThemeData light = ThemeData(
    useMaterial3: true,
    visualDensity: VisualDensity.standard,
    fontFamily: _font,
    colorScheme: ColorScheme.fromSeed(seedColor: TocoPalette.cherry).copyWith(
      primary: TocoPalette.cherry,
      onPrimary: TocoPalette.white,
      primaryContainer: TocoPalette.cherrySoft,
      onPrimaryContainer: TocoPalette.cherryDeep,
      secondary: TocoPalette.goldInk,
      onSecondary: TocoPalette.white,
      secondaryContainer: TocoPalette.goldSoft,
      onSecondaryContainer: TocoPalette.goldInk,
      surface: TocoPalette.white,
      surfaceContainerLowest: TocoPalette.white,
      surfaceContainerLow: TocoPalette.ivory,
      surfaceContainer: TocoPalette.goldSoft,
      surfaceContainerHigh: TocoPalette.cherrySoft,
      surfaceTint: Colors.transparent,
      onSurface: TocoPalette.ink,
      onSurfaceVariant: TocoPalette.muted,
      outline: TocoPalette.outline,
      outlineVariant: TocoPalette.border,
      error: TocoPalette.error,
      onError: TocoPalette.white,
      errorContainer: TocoPalette.cherrySoft,
      onErrorContainer: TocoPalette.cherryDeep,
    ),
    scaffoldBackgroundColor: TocoPalette.white,
    textTheme: const TextTheme(
      displaySmall: TextStyle(
        fontSize: 38,
        fontWeight: FontWeight.w700,
        height: 1.09,
        letterSpacing: -0.9,
      ),
      headlineMedium: TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        height: 1.14,
        letterSpacing: -0.75,
      ),
      headlineSmall: TextStyle(
        fontSize: 23,
        fontWeight: FontWeight.w700,
        height: 1.25,
        letterSpacing: -0.35,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 1.28,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        height: 1.32,
      ),
      bodyLarge: TextStyle(fontSize: 16, height: 1.45),
      bodyMedium: TextStyle(fontSize: 14, height: 1.42),
      bodySmall: TextStyle(fontSize: 13, height: 1.4),
      labelLarge: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      labelMedium: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      labelSmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
    ),
    iconTheme: const IconThemeData(color: TocoPalette.muted, size: 22),
    appBarTheme: const AppBarTheme(
      backgroundColor: TocoPalette.white,
      foregroundColor: TocoPalette.ink,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: _buttonShape,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: TocoSpace.xl,
          vertical: TocoSpace.md,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: _buttonShape,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: TocoSpace.lg,
          vertical: TocoSpace.md,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: _buttonShape,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: TocoSpace.md,
          vertical: TocoSpace.sm,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: TocoPalette.white,
      contentPadding: const EdgeInsets.all(TocoSpace.lg),
      border: _fieldBorder(TocoPalette.outline),
      enabledBorder: _fieldBorder(TocoPalette.outline),
      focusedBorder: _fieldBorder(TocoPalette.cherry, 2),
      errorBorder: _fieldBorder(TocoPalette.error),
      focusedErrorBorder: _fieldBorder(TocoPalette.error, 2),
      errorMaxLines: 4,
    ),
    cardTheme: const CardThemeData(
      color: TocoPalette.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(TocoRadius.surface)),
        side: BorderSide(color: TocoPalette.border),
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: TocoPalette.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: Color(0x382F2018),
      elevation: 4,
      shape: _cardShape,
      menuPadding: EdgeInsets.symmetric(vertical: TocoSpace.sm),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: TocoPalette.white,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(TocoRadius.feature)),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: TocoPalette.border,
      thickness: 1,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: TocoPalette.cherry,
      linearTrackColor: TocoPalette.cherrySoft,
      linearMinHeight: TocoSpace.xs,
      borderRadius: BorderRadius.all(Radius.circular(TocoSpace.xs)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: TocoPalette.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 72,
      indicatorColor: TocoPalette.cherrySoft,
      indicatorShape: const StadiumBorder(),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? TocoPalette.cherry
              : TocoPalette.muted,
          size: 22,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? TocoPalette.cherry
              : TocoPalette.muted,
          fontFamily: _font,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: TocoPalette.white,
      indicatorColor: TocoPalette.cherrySoft,
      indicatorShape: StadiumBorder(side: BorderSide(color: Color(0xFFE9C5C9))),
      useIndicator: true,
      elevation: 0,
      selectedIconTheme: IconThemeData(color: TocoPalette.cherry, size: 22),
      unselectedIconTheme: IconThemeData(color: TocoPalette.muted, size: 22),
      selectedLabelTextStyle: TextStyle(
        fontFamily: _font,
        color: TocoPalette.cherry,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: _font,
        color: TocoPalette.muted,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}
