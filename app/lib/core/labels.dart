import 'package:material_ui/material_ui.dart';

/// Human-readable labels and icons for server codes.
String label(String? code) {
  if (code == null || code.isEmpty) return '-';
  const special = {'RICKSHAW_BIKE': 'Rickshaw / bike', 'EN_ROUTE': 'En route', 'ON_SCENE': 'On scene'};
  if (special.containsKey(code)) return special[code]!;
  final words = code.toLowerCase().split('_');
  return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
}

IconData categoryIcon(String? category) => switch (category) {
      'FIRE' => Icons.local_fire_department,
      'FLOOD' => Icons.water,
      'ACCIDENT' => Icons.car_crash,
      'MEDICAL' => Icons.medical_services,
      'COLLAPSE' => Icons.domain_disabled,
      'ROADBLOCK' => Icons.block,
      _ => Icons.warning_amber,
    };

IconData modeIcon(String mode) => switch (mode) {
      'WALK' => Icons.directions_walk,
      'RICKSHAW_BIKE' => Icons.pedal_bike,
      'BUS' => Icons.directions_bus,
      _ => Icons.directions_car,
    };

String ago(DateTime? time) {
  if (time == null) return '';
  final d = DateTime.now().difference(time);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

String km(double metres) => metres < 1000 ? '${metres.round()} m' : '${(metres / 1000).toStringAsFixed(1)} km';
