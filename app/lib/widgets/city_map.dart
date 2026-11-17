import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../core/labels.dart';
import '../core/location.dart';
import '../core/theme.dart';
import '../models/models.dart';

LatLng ll(List<double> p) => LatLng(p[0], p[1]);

/// OpenStreetMap of Dhaka with incidents, road status lines, units and a route.
class CityMap extends StatelessWidget {
  final List<Incident> incidents;
  final List<RoadSegment> roads;
  final List<Unit> units;
  final RouteResult? route;
  final LatLng? pin;
  final LatLng center;
  final double zoom;
  final MapController? controller;
  final void Function(Incident)? onIncidentTap;
  final void Function(LatLng)? onMapTap;
  final bool dark;

  const CityMap({
    super.key,
    this.incidents = const [],
    this.roads = const [],
    this.units = const [],
    this.route,
    this.pin,
    this.center = dhakaCentre,
    this.zoom = 12.5,
    this.controller,
    this.onIncidentTap,
    this.onMapTap,
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        minZoom: 10,
        maxZoom: 18,
        onTap: onMapTap == null ? null : (_, point) => onMapTap!(point),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.uddharnow.uddharnow',
          tileBuilder: dark ? darkModeTileBuilder : null,
        ),
        if (route != null)
          PolylineLayer(polylines: [
            Polyline(points: [for (final p in route!.polyline) ll(p)], strokeWidth: 6, color: AppColors.low),
          ]),
        PolylineLayer(polylines: [
          for (final road in roads)
            if (road.status != 'CLEAR')
              Polyline(
                points: [for (final p in road.polyline) ll(p)],
                strokeWidth: 7,
                color: AppColors.road(road.status),
                pattern: road.status == 'PARTIAL'
                    ? StrokePattern.dashed(segments: const [12, 8])
                    : const StrokePattern.solid(),
              ),
        ]),
        MarkerLayer(markers: [
          for (final unit in units)
            Marker(
              point: LatLng(unit.lat, unit.lng),
              width: 34,
              height: 34,
              child: Tooltip(
                message: '${unit.code} - ${label(unit.status)}',
                child: CircleAvatar(
                  backgroundColor: AppColors.status(unit.status),
                  child: Icon(unit.type == 'AMBULANCE' ? Icons.local_hospital : Icons.fire_truck,
                      size: 18, color: Colors.white),
                ),
              ),
            ),
          for (final incident in incidents)
            Marker(
              point: LatLng(incident.lat, incident.lng),
              width: 44,
              height: 44,
              child: GestureDetector(
                onTap: onIncidentTap == null ? null : () => onIncidentTap!(incident),
                child: _IncidentPin(incident),
              ),
            ),
          if (pin != null)
            Marker(
              point: pin!,
              width: 40,
              height: 40,
              alignment: Alignment.topCenter,
              child: const Icon(Icons.location_pin, size: 40, color: AppColors.critical),
            ),
        ]),
        const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
      ],
    );
  }
}

class _IncidentPin extends StatelessWidget {
  final Incident incident;
  const _IncidentPin(this.incident);

  @override
  Widget build(BuildContext context) {
    final color = AppColors.priority(incident.priority);
    return Tooltip(
      message: '${incident.id} ${label(incident.category)} - ${label(incident.priority)}',
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
          ),
          child: Center(child: Icon(categoryIcon(incident.category), color: Colors.white, size: 22)),
        ),
        if (incident.reportCount > 1)
          Positioned(
            right: -6,
            top: -6,
            child: CircleAvatar(
              radius: 10,
              backgroundColor: Colors.black87,
              child: Text('${incident.reportCount}', style: const TextStyle(fontSize: 11, color: Colors.white)),
            ),
          ),
      ]),
    );
  }
}
