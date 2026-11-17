import 'package:material_ui/material_ui.dart';

/// Colour tokens from the PRD. Status colours always come with a label or
/// icon, never colour alone.
class AppColors {
  static const critical = Color(0xFFEF4444); // critical incident / blocked road
  static const high = Color(0xFFF97316);
  static const medium = Color(0xFFEAB308); // medium priority / partial road
  static const low = Color(0xFF3B82F6); // low priority / navigation path
  static const clear = Color(0xFF10B981); // resolved / clear road / safe route
  static const night = Color(0xFF0F172A); // command-center background

  static Color priority(String? value) => switch (value) {
        'CRITICAL' => critical,
        'HIGH' => high,
        'MEDIUM' => medium,
        'LOW' => low,
        _ => Colors.grey,
      };

  static Color road(String? status) => switch (status) {
        'BLOCKED' => critical,
        'PARTIAL' => medium,
        _ => clear,
      };

  static Color status(String? value) => switch (value) {
        'SUBMITTED' => Colors.blueGrey,
        'VERIFIED' => low,
        'DISPATCHED' => high,
        'RESOLVED' => clear,
        'REJECTED' => Colors.grey,
        'AVAILABLE' => clear,
        'EN_ROUTE' => high,
        'ON_SCENE' => critical,
        'OFFLINE' => Colors.grey,
        _ => Colors.grey,
      };
}

class AppTheme {
  static ThemeData _base(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.critical,
      brightness: brightness,
      surface: brightness == Brightness.dark ? AppColors.night : null,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(vertical: 4)),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    );
  }

  /// Light for citizens and responders outdoors.
  static final light = _base(Brightness.light);

  /// Dark for the dispatcher command center.
  static final dark = _base(Brightness.dark);
}
