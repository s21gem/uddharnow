import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons.dart';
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
  return ref
      .watch(apiProvider)
      .nearby(point.latitude, point.longitude, radiusKm: 15, category: ref.watch(categoryFilterProvider));
});

final roadsProvider = FutureProvider.autoDispose<List<RoadSegment>>((ref) => ref.watch(apiProvider).roads());

final servicesProvider = FutureProvider.autoDispose.family<List<Place>, LatLng>(
  (ref, point) => ref.watch(apiProvider).services(point.latitude, point.longitude, radiusKm: 5),
);

/// Citizen and guest home: the live city map with hazards and road status.
class HomeMapScreen extends ConsumerStatefulWidget {
  const HomeMapScreen({super.key});
  @override
  ConsumerState<HomeMapScreen> createState() => _HomeMapScreenState();
}

class _HomeMapScreenState extends ConsumerState<HomeMapScreen> {
  final _map = MapController();
  final _sheet = DraggableScrollableController();
  final _dismissedVotes = <String>{};
  bool _showServices = false;

  @override
  Widget build(BuildContext context) {
    ref.listen(liveEventsProvider, (_, next) {
      final type = next.value?.type ?? '';
      if (type.startsWith('incident.') || type == 'reconnected') ref.invalidate(nearbyProvider);
      if (type.startsWith('road.') || type == 'reconnected') ref.invalidate(roadsProvider);
      if (type == 'reconnected' && ref.read(metaProvider).hasError) ref.invalidate(metaProvider);
    });
    final session = ref.watch(sessionProvider);
    final meta = ref.watch(metaProvider).value;
    final nearby = ref.watch(nearbyProvider);
    final roads = ref.watch(roadsProvider).value ?? const <RoadSegment>[];
    final point = ref.watch(viewPointProvider).value ?? dhakaCentre;
    final filter = ref.watch(categoryFilterProvider);
    final services = _showServices ? (ref.watch(servicesProvider(point)).value ?? const <Place>[]) : const <Place>[];
    final incidents = [for (final (i, _) in nearby.value ?? const <(Incident, double)>[]) i];
    final problemRoads = roads.where((r) => r.status != 'CLEAR').toList();
    final votable = session == null ? null : problemRoads.where((r) => !_dismissedVotes.contains(r.id)).firstOrNull;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Stack(
        children: [
          CityMap(
            controller: _map,
            center: point,
            zoom: 13,
            incidents: incidents,
            roads: roads,
            services: services,
            origin: point == dhakaCentre ? null : point,
            onIncidentTap: (i) => _showIncident(context, i),
          ),
          // search bar, account button, filters
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: _SearchPill(onTap: () => context.push('/route'))),
                      const SizedBox(width: 10),
                      _AccountButton(signedIn: session != null, name: session?.user.name),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _FilterChip(
                          'All',
                          null,
                          filter == null,
                          () => ref.read(categoryFilterProvider.notifier).set(null),
                        ),
                        for (final c in meta?.categories ?? const <String>[])
                          _FilterChip(
                            label(c),
                            Ic.category(c),
                            filter == c,
                            () => ref.read(categoryFilterProvider.notifier).set(filter == c ? null : c),
                          ),
                        _FilterChip(
                          'Hospitals & fire stations',
                          Ic.hospital,
                          _showServices,
                          () => setState(() => _showServices = !_showServices),
                        ),
                      ],
                    ),
                  ),
                  if (votable != null) ...[
                    const SizedBox(height: 10),
                    Enter(
                      child: _RoadVoteCard(
                        road: votable,
                        onDone: () => setState(() => _dismissedVotes.add(votable.id)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // recenter button, just above the sheet
          Positioned(
            right: 14,
            bottom: MediaQuery.sizeOf(context).height * 0.30 + 12,
            child: _RoundButton(icon: Ic.locate, tooltip: 'Back to my location', onTap: () => _map.move(point, 14.5)),
          ),
          DraggableScrollableSheet(
            controller: _sheet,
            initialChildSize: 0.30,
            minChildSize: 0.14,
            maxChildSize: 0.86,
            snap: true,
            snapSizes: const [0.30, 0.86],
            builder: (context, scroll) => DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                boxShadow: const [BoxShadow(blurRadius: 24, color: Color(0x22000000), offset: Offset(0, -4))],
              ),
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 110),
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(color: scheme.outline, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SheetHeader(
                    alerts: nearby.value?.length,
                    closed: problemRoads.where((r) => r.status == 'BLOCKED').length,
                    slow: problemRoads.where((r) => r.status == 'PARTIAL').length,
                  ),
                  const SizedBox(height: 18),
                  AsyncBody(
                    nearby,
                    (rows) => rows.isEmpty
                        ? const EmptyState(
                            icon: Ic.shield,
                            title: 'All clear nearby',
                            message: 'No verified hazards within 15 km. Spot one? Report it and help others avoid it.',
                          )
                        : Column(
                            children: [
                              for (final (i, (incident, metres)) in rows.indexed)
                                Enter(
                                  index: i,
                                  child: _AlertRow(
                                    incident: incident,
                                    metres: metres,
                                    onTap: () {
                                      _map.move(LatLng(incident.lat, incident.lng), 15.5);
                                      _sheet.animateTo(0.30, duration: Motion.base, curve: Motion.ease);
                                    },
                                  ),
                                ),
                            ],
                          ),
                    onRetry: () => ref.invalidate(nearbyProvider),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'report',
        backgroundColor: AppColors.rescue,
        foregroundColor: Colors.white,
        elevation: 3,
        onPressed: () => context.push('/report'),
        icon: const Icon(Ic.report),
        label: const Text('Report hazard', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
      ),
    );
  }

  void _showIncident(BuildContext context, Incident incident) {
    final color = AppColors.priority(incident.priority);
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconDisc(Ic.category(incident.category, filled: true), color, size: 52, solid: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label(incident.category), style: Theme.of(context).textTheme.headlineSmall),
                      Text(
                        '${label(incident.status)} - reported ${ago(incident.createdAt)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                PriorityBadge(incident.priority),
              ],
            ),
            const SizedBox(height: 16),
            if (incident.reportCount > 1)
              Text('${incident.reportCount} people reported this.', style: Theme.of(context).textTheme.bodyMedium),
            Text(
              'Responders have been told. Avoid the area if you can.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                context.push('/route');
              },
              icon: const Icon(Ic.route, size: 20),
              label: const Text('Plan a route around it'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  final VoidCallback onTap;
  const _SearchPill({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Pressable(
      onTap: onTap,
      radius: BorderRadius.circular(999),
      child: Container(
        height: 54,
        padding: const EdgeInsets.only(left: 18, right: 6),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [BoxShadow(blurRadius: 18, color: Color(0x1F000000), offset: Offset(0, 4))],
        ),
        child: Row(
          children: [
            Icon(Ic.search, size: 20, color: scheme.onSurface),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Where to?', style: Theme.of(context).textTheme.titleSmall),
                  Text(
                    'Routes avoid closed and flooded roads',
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const LiveDot(compact: true),
          ],
        ),
      ),
    );
  }
}

class _AccountButton extends StatelessWidget {
  final bool signedIn;
  final String? name;
  const _AccountButton({required this.signedIn, this.name});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = (name ?? '').isEmpty ? null : name!.trim()[0].toUpperCase();
    return PopupMenuButton<String>(
      tooltip: signedIn ? 'Account' : 'Log in',
      offset: const Offset(0, 60),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.radiusSm)),
      onSelected: (value) => context.push(value),
      itemBuilder: (_) => [
        if (signedIn) const PopupMenuItem(value: '/my-reports', child: _MenuRow(Ic.list, 'My reports')),
        if (!signedIn) const PopupMenuItem(value: '/login', child: _MenuRow(Ic.signIn, 'Log in')),
        const PopupMenuItem(value: '/route', child: _MenuRow(Ic.route, 'Safe route')),
        const PopupMenuItem(value: '/settings', child: _MenuRow(Ic.settings, 'Settings')),
      ],
      child: Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: signedIn ? AppColors.ink : scheme.surface,
          shape: BoxShape.circle,
          boxShadow: const [BoxShadow(blurRadius: 18, color: Color(0x1F000000), offset: Offset(0, 4))],
        ),
        child: Center(
          child: initial != null
              ? Text(initial, style: AppType.heading(20, color: Colors.white))
              : Icon(Ic.user, color: scheme.onSurface),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _MenuRow(this.icon, this.text);
  @override
  Widget build(BuildContext context) => Row(children: [Icon(icon, size: 19), const SizedBox(width: 12), Text(text)]);
}

class _FilterChip extends StatelessWidget {
  final String text;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  const _FilterChip(this.text, this.icon, this.selected, this.onTap);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.surface : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Pressable(
        onTap: onTap,
        radius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: Motion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? scheme.onSurface : scheme.surface,
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [BoxShadow(blurRadius: 10, color: Color(0x14000000), offset: Offset(0, 2))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
              Text(
                text,
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onTap,
        radius: BorderRadius.circular(999),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: scheme.surface,
            shape: BoxShape.circle,
            boxShadow: const [BoxShadow(blurRadius: 14, color: Color(0x1F000000), offset: Offset(0, 3))],
          ),
          child: Icon(icon, size: 21, color: scheme.onSurface),
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  final int? alerts;
  final int closed;
  final int slow;
  const _SheetHeader({required this.alerts, required this.closed, required this.slow});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: Figure(alerts == null ? '-' : '$alerts', alerts == 1 ? 'alert near you' : 'alerts near you')),
        Expanded(
          child: Figure(
            '$closed',
            closed == 1 ? 'road closed' : 'roads closed',
            color: closed > 0 ? AppColors.rescue : null,
          ),
        ),
        Expanded(
          child: Figure('$slow', slow == 1 ? 'road slow' : 'roads slow', color: slow > 0 ? AppColors.amber : null),
        ),
      ],
    );
  }
}

class _AlertRow extends StatelessWidget {
  final Incident incident;
  final double metres;
  final VoidCallback onTap;
  const _AlertRow({required this.incident, required this.metres, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = AppColors.priority(incident.priority);
    return Pressable(
      onTap: onTap,
      radius: BorderRadius.circular(AppSpace.radiusSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          children: [
            IconDisc(Ic.category(incident.category, filled: true), color, size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label(incident.category), style: text.titleMedium),
                  Text('${label(incident.status)} - ${ago(incident.createdAt)}', style: text.bodySmall),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(km(metres), style: AppType.code(13.5, color: text.titleMedium?.color)),
                const SizedBox(height: 4),
                PriorityBadge(incident.priority),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Can vehicles pass?" - a one-tap crowd check for a nearby problem road.
class _RoadVoteCard extends ConsumerWidget {
  final RoadSegment road;
  final VoidCallback onDone;
  const _RoadVoteCard({required this.road, required this.onDone});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Ic.road(road.status), size: 18, color: AppColors.road(road.status)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Can vehicles pass ${road.name} now?',
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(tooltip: 'Not now', onPressed: onDone, icon: const Icon(Ic.close, size: 18)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (final (status, text) in const [('CLEAR', 'Yes, clear'), ('PARTIAL', 'Slow'), ('BLOCKED', 'Blocked')])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.road(status),
                      side: BorderSide(color: AppColors.road(status).withValues(alpha: 0.5)),
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () async {
                      onDone();
                      await runAction(
                        context,
                        () => ref.read(apiProvider).vote(road.id, status),
                        success: 'Thanks - your answer helps others plan',
                      );
                    },
                    child: Text(text),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
