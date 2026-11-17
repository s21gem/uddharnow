import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/labels.dart';
import '../../core/location.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';
import 'home_map_screen.dart' show roadsProvider;

/// Origin -> destination by travel mode, avoiding blocked and slow roads.
class SafeRouteScreen extends ConsumerStatefulWidget {
  const SafeRouteScreen({super.key});
  @override
  ConsumerState<SafeRouteScreen> createState() => _SafeRouteScreenState();
}

class _SafeRouteScreenState extends ConsumerState<SafeRouteScreen> {
  Area? _from, _to;
  LatLng? _gps;
  String _mode = 'CAR';
  RouteResult? _route;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    currentPosition().then((p) {
      if (mounted && p != null && insideDhaka(p)) setState(() => _gps = p);
    });
  }

  LatLng? get _origin => _from != null ? LatLng(_from!.lat, _from!.lng) : _gps;

  Future<void> _find() async {
    final origin = _origin;
    if (origin == null || _to == null) return showMessage(context, 'Choose where you start and where you are going', error: true);
    setState(() => _busy = true);
    await runAction(context, () async {
      final route = await ref.read(apiProvider).safeRoute(origin.latitude, origin.longitude, _to!.lat, _to!.lng, _mode);
      setState(() => _route = route);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveEventsProvider, (_, next) {
      if ((next.value?.type ?? '').startsWith('road.')) {
        ref.invalidate(roadsProvider);
        if (_route != null) _find(); // a road changed: recompute the route
      }
    });
    final meta = ref.watch(metaProvider);
    final roads = ref.watch(roadsProvider).value ?? const [];
    final route = _route;
    return Scaffold(
      appBar: AppBar(title: const Text('Safe route'), actions: const [LiveDot()]),
      body: AsyncBody(meta, (m) {
        final panel = Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<Area?>(
              initialValue: _from,
              decoration: const InputDecoration(labelText: 'From', prefixIcon: Icon(Icons.trip_origin)),
              items: [
                DropdownMenuItem(value: null, child: Text(_gps == null ? 'Choose a start' : 'My location')),
                for (final a in m.areas) DropdownMenuItem(value: a, child: Text(a.name)),
              ],
              onChanged: (a) => setState(() => _from = a),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Area>(
              initialValue: _to,
              decoration: const InputDecoration(labelText: 'To', prefixIcon: Icon(Icons.place)),
              items: [for (final a in m.areas) DropdownMenuItem(value: a, child: Text(a.name))],
              onChanged: (a) => setState(() => _to = a),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                for (final mode in m.travelModes)
                  ButtonSegment(value: mode, icon: Icon(modeIcon(mode)), tooltip: label(mode)),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _find,
              icon: const Icon(Icons.alt_route),
              label: Text(_busy ? 'Finding...' : 'Find safe route'),
            ),
            if (route != null) _summary(route),
          ]),
        );
        return LayoutBuilder(builder: (context, size) {
          final map = CityMap(
            key: ValueKey(route?.polyline.length),
            roads: roads,
            route: route,
            center: route == null ? (_origin ?? dhakaCentre) : ll(route.polyline[route.polyline.length ~/ 2]),
            zoom: route == null ? 12 : 13,
            pin: _to == null ? null : LatLng(_to!.lat, _to!.lng),
          );
          if (size.maxWidth >= 900) {
            return Row(children: [SizedBox(width: 380, child: SingleChildScrollView(child: panel)), Expanded(child: map)]);
          }
          return Column(children: [panel, Expanded(child: map)]);
        });
      }, onRetry: () => ref.invalidate(metaProvider)),
    );
  }

  Widget _summary(RouteResult r) => Card(
        color: (r.avoided > 0 ? AppColors.clear : AppColors.low).withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${km(r.distanceM)} - about ${r.minutes.round()} min by ${label(r.mode).toLowerCase()}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            if (r.avoided > 0)
              Text('Avoids ${r.avoided} blocked or slow road section${r.avoided == 1 ? '' : 's'}'
                  '${r.extraM > 0 ? ' (${km(r.extraM)} longer than the direct way)' : ''}'),
            if (r.avoided == 0) const Text('No reported problems on this route.'),
            if (r.streetNames.isNotEmpty)
              Text('Via ${r.streetNames.take(5).join(' > ')}', maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );
}
