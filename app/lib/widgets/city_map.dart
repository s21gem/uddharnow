import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../core/icons.dart';
import '../core/labels.dart';
import '../core/location.dart';
import '../core/providers.dart';
import '../core/theme.dart';
import '../models/models.dart';
import 'common.dart';

LatLng ll(List<double> p) => LatLng(p[0], p[1]);

/// Washes out the base map a little so hazards and routes stand out.
const _mutedTiles = ColorFilter.matrix([
  0.62, 0.30, 0.08, 0, 14, //
  0.18, 0.74, 0.08, 0, 14,
  0.18, 0.30, 0.52, 0, 16,
  0, 0, 0, 1, 0,
]);

/// Map used on every screen: road status, incidents, units, services and routes.
/// Tiles come through our server's cache.
class CityMap extends ConsumerWidget {
  final List<Incident> incidents;
  final List<RoadSegment> roads;
  final List<Unit> units;
  final List<Place> services;
  final RouteResult? route;
  final List<RouteResult> otherRoutes;
  final LatLng? pin;
  final LatLng? origin;
  final LatLng center;
  final double zoom;
  final MapController? controller;
  final void Function(Incident)? onIncidentTap;
  final void Function(RouteResult)? onRouteTap;
  final void Function(LatLng)? onMapTap;
  final void Function(MapCamera)? onMoved;
  final bool dark;
  final String? selectedIncidentId;

  const CityMap({
    super.key,
    this.incidents = const [],
    this.roads = const [],
    this.units = const [],
    this.services = const [],
    this.route,
    this.otherRoutes = const [],
    this.pin,
    this.origin,
    this.center = dhakaCentre,
    this.zoom = 12.5,
    this.controller,
    this.onIncidentTap,
    this.onRouteTap,
    this.onMapTap,
    this.onMoved,
    this.dark = false,
    this.selectedIncidentId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        minZoom: 10,
        maxZoom: 18.5,
        backgroundColor: dark ? AppColors.night : AppColors.paper,
        onTap: onMapTap == null ? null : (_, point) => onMapTap!(point),
        onPositionChanged: onMoved == null ? null : (camera, hasGesture) => onMoved!(camera),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      ),
      children: [
        TileLayer(
          urlTemplate: api.tileUrl,
          fallbackUrl: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.uddharnow.uddharnow',
          tileBuilder: dark
              ? darkModeTileBuilder
              : (context, tile, _) => ColorFiltered(colorFilter: _mutedTiles, child: tile),
        ),
        // white outline under the coloured line so it shows on any background
        PolylineLayer(
          polylines: [
            for (final road in roads)
              if (road.status != 'CLEAR')
                Polyline(
                  points: [for (final p in road.polyline) ll(p)],
                  strokeWidth: 6,
                  color: AppColors.road(road.status),
                  borderStrokeWidth: 2.5,
                  borderColor: dark ? AppColors.night : Colors.white,
                  pattern: road.status == 'PARTIAL'
                      ? StrokePattern.dashed(segments: const [14, 9])
                      : const StrokePattern.solid(),
                ),
          ],
        ),
        for (final other in otherRoutes) _RouteLine(route: other, selected: false, onTap: onRouteTap),
        if (route != null) _RouteLine(route: route!, selected: true, onTap: onRouteTap),
        MarkerLayer(
          markers: [
            for (final place in services)
              Marker(
                point: LatLng(place.lat, place.lng),
                width: 28,
                height: 28,
                child: Tooltip(
                  message: '${place.name} (${label(place.kind.toUpperCase())})',
                  child: _ServiceMarker(place.kind),
                ),
              ),
            for (final unit in units)
              Marker(
                point: LatLng(unit.lat, unit.lng),
                width: 34,
                height: 34,
                child: Tooltip(message: '${unit.code} - ${label(unit.status)}', child: _UnitMarker(unit)),
              ),
            for (final incident in incidents)
              Marker(
                point: LatLng(incident.lat, incident.lng),
                width: 64,
                height: 64,
                child: GestureDetector(
                  onTap: onIncidentTap == null ? null : () => onIncidentTap!(incident),
                  child: _IncidentMarker(incident, selected: incident.id == selectedIncidentId),
                ),
              ),
            if (origin != null) Marker(point: origin!, width: 22, height: 22, child: const _OriginDot()),
            if (pin != null)
              Marker(
                point: pin!,
                width: 44,
                height: 44,
                alignment: Alignment.topCenter,
                child: Icon(Ic.pin, size: 40, color: dark ? AppColors.nightInk : AppColors.ink),
              ),
          ],
        ),
        const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
      ],
    );
  }
}

/// A route that draws itself from start to end when it first appears.
class _RouteLine extends StatelessWidget {
  final RouteResult route;
  final bool selected;
  final void Function(RouteResult)? onTap;
  const _RouteLine({required this.route, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    final points = [for (final p in route.polyline) ll(p)];
    if (points.length < 2) return const SizedBox.shrink();
    Widget layer(List<LatLng> visible) => PolylineLayer(
      polylines: [
        Polyline(
          points: visible,
          strokeWidth: selected ? 7 : 5,
          color: selected ? AppColors.river : AppColors.inkFaint.withValues(alpha: 0.75),
          borderStrokeWidth: selected ? 3 : 2,
          borderColor: Colors.white,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
      ],
    );
    if (!selected || Motion.reduced(context)) return layer(points);
    return TweenAnimationBuilder<double>(
      key: ValueKey(Object.hash(route.distanceM, route.minutes, points.length)),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOutCubic,
      builder: (context, t, _) =>
          layer(points.sublist(0, (2 + (points.length - 2) * t).round().clamp(2, points.length))),
    );
  }
}

class _IncidentMarker extends StatelessWidget {
  final Incident incident;
  final bool selected;
  const _IncidentMarker(this.incident, {this.selected = false});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.priority(incident.priority);
    final urgent = incident.priority == 'CRITICAL' || incident.priority == 'HIGH';
    final core = AnimatedContainer(
      duration: Motion.base,
      width: selected ? 42 : 34,
      height: selected ? 42 : 34,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: selected ? 3 : 2.5),
        boxShadow: [BoxShadow(blurRadius: 10, color: color.withValues(alpha: 0.45), offset: const Offset(0, 3))],
      ),
      child: Icon(Ic.category(incident.category, filled: true), color: Colors.white, size: selected ? 21 : 17),
    );
    return Tooltip(
      message: '${incident.id} - ${label(incident.category)} - ${label(incident.priority)}',
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (urgent && !Motion.reduced(context))
            Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2),
                  ),
                )
                .animate(onPlay: (c) => c.repeat())
                .scale(begin: const Offset(1, 1), end: const Offset(1.9, 1.9), duration: 1600.ms, curve: Curves.easeOut)
                .fadeOut(duration: 1600.ms, curve: Curves.easeIn),
          core,
          if (incident.reportCount > 1)
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.ink,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  '${incident.reportCount}',
                  style: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _UnitMarker extends StatelessWidget {
  final Unit unit;
  const _UnitMarker(this.unit);
  @override
  Widget build(BuildContext context) {
    final color = AppColors.status(unit.status);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color, width: 2),
        boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26, offset: Offset(0, 2))],
      ),
      child: Icon(Ic.unit(unit.type), size: 18, color: color),
    );
  }
}

class _ServiceMarker extends StatelessWidget {
  final String kind;
  const _ServiceMarker(this.kind);
  @override
  Widget build(BuildContext context) {
    final color = kind == 'hospital'
        ? AppColors.rescue
        : kind == 'fire_station'
        ? AppColors.ember
        : AppColors.river;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
      child: Icon(Ic.place(kind), size: 15, color: color),
    );
  }
}

class _OriginDot extends StatelessWidget {
  const _OriginDot();
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.river,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 4),
      boxShadow: [BoxShadow(blurRadius: 8, color: AppColors.river.withValues(alpha: 0.5))],
    ),
  );
}
