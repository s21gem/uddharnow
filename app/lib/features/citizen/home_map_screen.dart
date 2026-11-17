import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/labels.dart';
import '../../core/location.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';

/// Where the citizen is looking from: GPS if allowed, else the city centre.
final viewPointProvider = FutureProvider<LatLng>((ref) async {
  final here = await currentPosition();
  return here != null && insideDhaka(here) ? here : dhakaCentre;
});

final categoryFilterProvider = NotifierProvider<CategoryFilter, String?>(CategoryFilter.new);

class CategoryFilter extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? value) => state = value;
}

final nearbyProvider = FutureProvider.autoDispose<List<(Incident, double)>>((ref) async {
  final point = await ref.watch(viewPointProvider.future);
  return ref.watch(apiProvider).nearby(point.latitude, point.longitude,
      radiusKm: 15, category: ref.watch(categoryFilterProvider));
});

final roadsProvider = FutureProvider.autoDispose<List<RoadSegment>>((ref) => ref.watch(apiProvider).roads());

/// Citizen and guest home: live map, road status, nearby alerts.
class HomeMapScreen extends ConsumerStatefulWidget {
  const HomeMapScreen({super.key});
  @override
  ConsumerState<HomeMapScreen> createState() => _HomeMapScreenState();
}

class _HomeMapScreenState extends ConsumerState<HomeMapScreen> {
  final _map = MapController();
  final _seenSegments = <String>{};

  @override
  Widget build(BuildContext context) {
    // Refresh when anything public changes on the server.
    ref.listen(liveEventsProvider, (_, next) {
      final type = next.value?.type ?? '';
      if (type.startsWith('incident.') || type == 'reconnected') ref.invalidate(nearbyProvider);
      if (type.startsWith('road.') || type == 'reconnected') ref.invalidate(roadsProvider);
      if (type == 'reconnected' && ref.read(metaProvider).hasError) ref.invalidate(metaProvider);
    });
    final session = ref.watch(sessionProvider);
    final meta = ref.watch(metaProvider).value;
    final nearby = ref.watch(nearbyProvider);
    final roads = ref.watch(roadsProvider).value ?? const [];
    final point = ref.watch(viewPointProvider).value ?? dhakaCentre;
    final filter = ref.watch(categoryFilterProvider);
    final incidents = [for (final (i, _) in nearby.value ?? const <(Incident, double)>[]) i];
    final blocked = roads.where((r) => r.status != 'CLEAR').toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('UddharNow'),
        actions: [
          const LiveDot(),
          if (session != null)
            IconButton(tooltip: 'My reports', onPressed: () => context.push('/my-reports'), icon: const Icon(Icons.list_alt)),
          IconButton(
            tooltip: session == null ? 'Log in' : 'Settings',
            onPressed: () => context.push(session == null ? '/login' : '/settings'),
            icon: Icon(session == null ? Icons.login : Icons.settings),
          ),
        ],
      ),
      body: Stack(children: [
        CityMap(
          controller: _map,
          center: point,
          zoom: 13,
          incidents: incidents,
          roads: roads,
          pin: point == dhakaCentre ? null : point,
          onIncidentTap: (i) => _showIncident(context, i),
        ),
        // Category filter chips
        Positioned(
          left: 8,
          right: 8,
          top: 8,
          child: SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              _chip('All', filter == null, () => ref.read(categoryFilterProvider.notifier).set(null)),
              for (final c in meta?.categories ?? const <String>[])
                _chip(label(c), filter == c, () => ref.read(categoryFilterProvider.notifier).set(c), categoryIcon(c)),
            ]),
          ),
        ),
        // Road-status vote prompt for a nearby problem road (one per session).
        if (session != null)
          for (final road in blocked.where((r) => !_seenSegments.contains(r.id)).take(1))
            Positioned(left: 8, right: 8, top: 56, child: _voteCard(road)),
        DraggableScrollableSheet(
          initialChildSize: 0.28,
          minChildSize: 0.12,
          maxChildSize: 0.8,
          builder: (context, scroll) => Material(
            elevation: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: AsyncBody(
              nearby,
              (rows) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
                Center(
                  child: Container(
                      width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey, borderRadius: BorderRadius.circular(2))),
                ),
                const SizedBox(height: 8),
                Text('${rows.length} active alert${rows.length == 1 ? '' : 's'} nearby'
                    '${blocked.isEmpty ? '' : ' - ${blocked.length} road${blocked.length == 1 ? '' : 's'} affected'}',
                    style: Theme.of(context).textTheme.titleMedium),
                for (final (incident, metres) in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                        backgroundColor: AppColors.priority(incident.priority),
                        child: Icon(categoryIcon(incident.category), color: Colors.white)),
                    title: Text('${label(incident.category)} - ${km(metres)} away'),
                    subtitle: Text('${label(incident.status)} - ${ago(incident.createdAt)}'),
                    trailing: PriorityBadge(incident.priority),
                    onTap: () => _map.move(LatLng(incident.lat, incident.lng), 15),
                  ),
                if (rows.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No verified hazards near you.')),
              ]),
              onRetry: () => ref.invalidate(nearbyProvider),
            ),
          ),
        ),
      ]),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Row(mainAxisSize: MainAxisSize.min, children: [
        FloatingActionButton.extended(
          heroTag: 'route',
          onPressed: () => context.push('/route'),
          icon: const Icon(Icons.alt_route),
          label: const Text('Safe route'),
        ),
        const SizedBox(width: 12),
        FloatingActionButton.extended(
          heroTag: 'report',
          backgroundColor: AppColors.critical,
          foregroundColor: Colors.white,
          onPressed: () => context.push('/report'),
          icon: const Icon(Icons.add_alert),
          label: const Text('Report'),
        ),
      ]),
    );
  }

  Widget _chip(String text, bool selected, VoidCallback onTap, [IconData? icon]) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: FilterChip(
          avatar: icon == null ? null : Icon(icon, size: 16),
          label: Text(text),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      );

  Widget _voteCard(RoadSegment road) => Card(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Can vehicles pass ${road.name} now?', style: const TextStyle(fontWeight: FontWeight.w600))),
              IconButton(
                  onPressed: () => setState(() => _seenSegments.add(road.id)), icon: const Icon(Icons.close, size: 18)),
            ]),
            Wrap(spacing: 8, children: [
              for (final (status, text) in const [('CLEAR', 'Clear'), ('PARTIAL', 'Slow / partial'), ('BLOCKED', 'Blocked')])
                OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.road(status)),
                  onPressed: () async {
                    setState(() => _seenSegments.add(road.id));
                    await runAction(context, () => ref.read(apiProvider).vote(road.id, status), success: 'Thanks for the update');
                  },
                  child: Text(text),
                ),
            ]),
          ]),
        ),
      );

  void _showIncident(BuildContext context, Incident incident) {
    showModalBottomSheet(
      context: context,
      builder: (_) => ListTile(
        leading: Icon(categoryIcon(incident.category), color: AppColors.priority(incident.priority), size: 36),
        title: Text('${label(incident.category)} - ${incident.reportCount} report(s)'),
        subtitle: Text('${label(incident.status)} - reported ${ago(incident.createdAt)}.\nAvoid the area if you can.'),
        trailing: PriorityBadge(incident.priority),
      ),
    );
  }
}
