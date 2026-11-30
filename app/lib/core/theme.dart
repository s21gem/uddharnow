import 'package:material_ui/material_ui.dart';

/// App colours. Red = danger, green = clear, amber = slow. Every status also
/// has an icon and a label, so colour is never the only signal.
class AppColors {
  // Neutrals (light)
  static const ink = Color(0xFF10212B); // primary text
  static const inkSoft = Color(0xFF4A5B66); // secondary text
  static const inkFaint = Color(0xFF8796A0); // captions, disabled
  static const paper = Color(0xFFF2F5F4); // app background (wet concrete)
  static const card = Color(0xFFFFFFFF);
  static const line = Color(0xFFDDE4E3);

  // Neutrals (dark, command center)
  static const night = Color(0xFF0B1419);
  static const nightCard = Color(0xFF13212A);
  static const nightRaised = Color(0xFF1A2C36);
  static const nightLine = Color(0xFF243844);
  static const nightInk = Color(0xFFE6EEF0);
  static const nightInkSoft = Color(0xFF93A7B1);

  // Signals
  static const rescue = Color(0xFFE5383B); // critical, blocked, report
  static const ember = Color(0xFFF2741B); // high priority
  static const amber = Color(0xFFF4A51C); // medium, partly passable
  static const river = Color(0xFF2F6FDB); // low priority, navigation, selected route
  static const safe = Color(0xFF00805A); // resolved, clear road, available unit (flag green)

  // older names still used by some screens
  static const critical = rescue;
  static const high = ember;
  static const medium = amber;
  static const low = river;
  static const clear = safe;

  static Color priority(String? value) => switch (value) {
    'CRITICAL' => rescue,
    'HIGH' => ember,
    'MEDIUM' => amber,
    'LOW' => river,
    _ => inkFaint,
  };

  static Color road(String? status) => switch (status) {
    'BLOCKED' => rescue,
    'PARTIAL' => amber,
    _ => safe,
  };

  static Color status(String? value) => switch (value) {
    'SUBMITTED' => inkSoft,
    'VERIFIED' => river,
    'DISPATCHED' => ember,
    'RESOLVED' => safe,
    'REJECTED' => inkFaint,
    'AVAILABLE' => safe,
    'EN_ROUTE' => ember,
    'ON_SCENE' => rescue,
    'OFFLINE' => inkFaint,
    _ => inkFaint,
  };
}

/// Fonts: Bricolage for headings, Hind Siliguri for text (it has Bangla),
/// IBM Plex Mono for IDs and times.
class AppType {
  static const display = 'Bricolage';
  static const body = 'Hind';
  static const mono = 'PlexMono';

  /// Bricolage is a variable font, so weight and width are set as axes.
  static TextStyle heading(double size, {double weight = 680, Color? color, double width = 92, double height = 1.08}) =>
      TextStyle(
        fontFamily: display,
        fontSize: size,
        height: height,
        letterSpacing: -0.02 * size,
        color: color,
        fontVariations: [
          FontVariation('wght', weight),
          FontVariation('wdth', width),
          FontVariation('opsz', size.clamp(12, 96)),
        ],
      );

  /// Big numerals for ETAs and counts.
  static TextStyle figure(double size, {Color? color}) =>
      heading(size, weight: 720, width: 84, color: color, height: 1);

  static TextStyle code(double size, {Color? color, FontWeight weight = FontWeight.w500}) =>
      TextStyle(fontFamily: mono, fontSize: size, color: color, fontWeight: weight, letterSpacing: 0.2);
}

class AppSpace {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0, xxl = 32.0;
  static const radius = 18.0; // cards and sheets
  static const radiusSm = 12.0; // inputs, tiles
}

class AppTheme {
  static ThemeData _base({required bool dark}) {
    final scheme = ColorScheme(
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: AppColors.rescue,
      onPrimary: Colors.white,
      secondary: AppColors.river,
      onSecondary: Colors.white,
      tertiary: AppColors.safe,
      onTertiary: Colors.white,
      error: AppColors.rescue,
      onError: Colors.white,
      surface: dark ? AppColors.nightCard : AppColors.card,
      onSurface: dark ? AppColors.nightInk : AppColors.ink,
      onSurfaceVariant: dark ? AppColors.nightInkSoft : AppColors.inkSoft,
      surfaceContainerLowest: dark ? AppColors.night : AppColors.paper,
      surfaceContainerLow: dark ? AppColors.night : AppColors.paper,
      surfaceContainer: dark ? AppColors.nightCard : const Color(0xFFF7F9F8),
      surfaceContainerHigh: dark ? AppColors.nightRaised : const Color(0xFFEAF0EE),
      surfaceContainerHighest: dark ? AppColors.nightLine : const Color(0xFFE1E8E6),
      outline: dark ? AppColors.nightLine : AppColors.line,
      outlineVariant: dark ? AppColors.nightLine : AppColors.line,
    );
    final ink = scheme.onSurface;
    final soft = scheme.onSurfaceVariant;
    final text = TextTheme(
      displaySmall: AppType.heading(34, color: ink),
      headlineMedium: AppType.heading(28, color: ink),
      headlineSmall: AppType.heading(22, color: ink),
      titleLarge: AppType.heading(19, weight: 640, color: ink),
      titleMedium: TextStyle(
        fontFamily: AppType.body,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: ink,
        height: 1.3,
      ),
      titleSmall: TextStyle(
        fontFamily: AppType.body,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: ink,
        height: 1.3,
      ),
      bodyLarge: TextStyle(fontFamily: AppType.body, fontSize: 16, color: ink, height: 1.45),
      bodyMedium: TextStyle(fontFamily: AppType.body, fontSize: 14.5, color: ink, height: 1.45),
      bodySmall: TextStyle(fontFamily: AppType.body, fontSize: 12.5, color: soft, height: 1.4),
      labelLarge: TextStyle(fontFamily: AppType.body, fontSize: 15, fontWeight: FontWeight.w600, color: ink),
      labelMedium: TextStyle(fontFamily: AppType.body, fontSize: 13, fontWeight: FontWeight.w600, color: soft),
      labelSmall: TextStyle(
        fontFamily: AppType.body,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: soft,
        letterSpacing: 0.4,
      ),
    );
    final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.radiusSm));
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: AppType.body,
      textTheme: text,
      scaffoldBackgroundColor: scheme.surfaceContainerLowest,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surfaceContainerLowest,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppType.heading(20, color: ink),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpace.radius),
          side: BorderSide(color: scheme.outline),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outline, space: 1, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? AppColors.nightRaised : const Color(0xFFF7F9F8),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpace.radiusSm),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpace.radiusSm),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpace.radiusSm),
          borderSide: BorderSide(color: ink, width: 1.6),
        ),
        labelStyle: TextStyle(color: soft),
        hintStyle: TextStyle(color: soft.withValues(alpha: 0.8)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: rounded,
          textStyle: const TextStyle(fontFamily: AppType.body, fontSize: 15.5, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: rounded,
          foregroundColor: ink,
          side: BorderSide(color: scheme.outline),
          textStyle: const TextStyle(fontFamily: AppType.body, fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ink,
          textStyle: const TextStyle(fontFamily: AppType.body, fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outline),
        backgroundColor: scheme.surface,
        selectedColor: ink,
        labelStyle: TextStyle(fontFamily: AppType.body, fontWeight: FontWeight.w600, color: ink, fontSize: 13.5),
        secondaryLabelStyle: const TextStyle(
          fontFamily: AppType.body,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        showCheckmark: false,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? AppColors.nightInk : AppColors.ink,
        contentTextStyle: TextStyle(
          fontFamily: AppType.body,
          color: dark ? AppColors.night : Colors.white,
          fontSize: 14.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.radiusSm)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.radius)),
        titleTextStyle: AppType.heading(21, color: ink),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: scheme.surfaceContainerHigh,
        selectedIconTheme: IconThemeData(color: ink),
        unselectedIconTheme: IconThemeData(color: soft),
        selectedLabelTextStyle: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelTextStyle: TextStyle(color: soft, fontSize: 12),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.surfaceContainerHigh,
        labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll(const TextStyle(fontFamily: AppType.body, fontWeight: FontWeight.w600)),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// Light for citizens and responders outdoors.
  static final light = _base(dark: false);

  /// Dark for the dispatcher command center.
  static final dark = _base(dark: true);
}
