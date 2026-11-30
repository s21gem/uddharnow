import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Centre of Dhaka, used when GPS is unavailable.
const dhakaCentre = LatLng(23.7800, 90.4000);

/// Current GPS position, or null if location is off or permission is refused.
Future<LatLng?> currentPosition() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return null;
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
    );
    return LatLng(position.latitude, position.longitude);
  } catch (_) {
    return null;
  }
}

/// The server only accepts points inside Dhaka (same box as SERVICE_BBOX).
bool insideDhaka(LatLng p) =>
    p.latitude >= 23.66 && p.latitude <= 23.90 && p.longitude >= 90.33 && p.longitude <= 90.51;
