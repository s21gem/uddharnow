import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/icons.dart';
import '../../core/labels.dart';
import '../../core/location.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';
import '../citizen/home_map_screen.dart' show roadsProvider;

final missionProvider = FutureProvider.autoDispose<(Unit, Incident?, List<Report>)>(
  (ref) => ref.watch(apiProvider).myMission(),
);

/// Route from the unit to its incident, avoiding closed roads.
final missionRouteProvider = FutureProvider.autoDispose.family<RouteResult?, (double, double, double, double)>((
  ref,
  p,
) async {
  try {
    return await ref.watch(apiProvider).safeRoute(p.$1, p.$2, p.$3, p.$4, 'CAR', alternatives: 0);
  } catch (_) {
    return null; // routing is a help, not a blocker
  }
});

/// Field responder: duty switch, current mission, arrival and completion.
class MissionScreen extends ConsumerStatefulWidget {
  const MissionScreen({super.key});
  @override
  ConsumerState<MissionScreen> createState() => _MissionScreenState();
}

class _MissionScreenState extends ConsumerState<MissionScreen> {
  Timer? _shareTimer;

  @override
  void dispose() {
    _shareTimer?.cancel();
    super.dispose();
  }

  /// While on a mission, send the unit's position every 15 seconds.
  void _syncLocationSharing(Unit unit) {
    final onMission = unit.currentIncidentId != null;
    if (onMission && _shareTimer == null) {
      _shareTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
        final here = await currentPosition();
        if (here != null && insideDhaka(here)) {
          try {
            await ref.read(apiProvider).moveUnit(here.latitude, here.longitude);
          } catch (_) {}
        }
      });
    } else if (!onMission && _shareTimer != null) {
      _shareTimer!.cancel();
      _shareTimer = null;
    }
  }

  Future<void> _do(Future<void> Function() action, String done) async {
    await runAction(context, action, success: done);
    ref.invalidate(missionProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveEventsProvider, (_, next) {
      final type = next.value?.type ?? '';
      if (type == 'mission.assigned') showMessage(context, 'New mission assigned');
      if (type.startsWith('unit.') ||
          type.startsWith('mission.') ||
          type.startsWith('incident.') ||
          type == 'reconnected') {
        ref.invalidate(missionProvider);
      }
      if (type.startsWith('road.')) ref.invalidate(roadsProvider);
    });
    final value = ref.watch(missionProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mission'),
        actions: [
          const LiveDot(),
          IconButton(tooltip: 'Safe route', onPressed: () => context.push('/route'), icon: const Icon(Ic.route)),
          IconButton(tooltip: 'Settings', onPressed: () => context.push('/settings'), icon: const Icon(Ic.settings)),
        ],
      ),
      body: AsyncBody(value, (data) {
        final (unit, incident, reports) = data;
        WidgetsBinding.instance.addPostFrameCallback((_) => _syncLocationSharing(unit));
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Enter(
                  child: _UnitHeader(
                    unit: unit,
                    onDuty: (on) =>
                        _do(() => ref.read(apiProvider).setDuty(on), on ? 'You are on duty' : 'You are off duty'),
                  ),
                ),
                const SizedBox(height: 16),
                if (incident == null)
                  Enter(
                    index: 1,
                    child: SurfaceCard(
                      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                      child: EmptyState(
                        icon: unit.onDuty ? Ic.timer : Ic.offline,
                        title: unit.onDuty ? 'Standing by' : 'You are off duty',
                        message: unit.onDuty
                            ? 'New missions appear here the moment the dispatcher assigns them.'
                            : 'Switch on duty to receive missions.',
                      ),
                    ),
                  )
                else
                  ..._mission(context, unit, incident, reports),
              ],
            ),
          ),
        );
      }, onRetry: () => ref.invalidate(missionProvider)),
    );
  }

  List<Widget> _mission(BuildContext context, Unit unit, Incident incident, List<Report> reports) {
    final api = ref.watch(apiProvider);
    final text = Theme.of(context).textTheme;
    final roads = ref.watch(roadsProvider).value ?? const <RoadSegment>[];
    final route = ref.watch(missionRouteProvider((unit.lat, unit.lng, incident.lat, incident.lng))).value;
    final linked = roads.where((r) => incident.roadSegmentIds.contains(r.id) && r.status != 'CLEAR').toList();
    final color = AppColors.priority(incident.priority);
    return [
      Enter(
        index: 1,
        child: SurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    IconDisc(Ic.category(incident.category, filled: true), color, size: 52, solid: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label(incident.category), style: text.headlineSmall),
                          Text(incident.id, style: AppType.code(12.5, color: text.bodySmall?.color)),
                        ],
                      ),
                    ),
                    PriorityBadge(incident.priority, solid: true),
                  ],
                ),
              ),
              SizedBox(
                height: 220,
                child: CityMap(
                  center: LatLng(incident.lat, incident.lng),
                  zoom: 14,
                  incidents: [incident],
                  units: [unit],
                  roads: roads,
                  route: route,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    if (route != null) ...[
                      Figure('${route.minutes.round()} min', km(route.distanceM), color: AppColors.river, size: 26),
                      const SizedBox(width: 16),
                    ],
                    Expanded(
                      child: Text(
                        route == null ? 'Route unavailable - use Open in Maps' : 'Fastest open road, avoiding closures',
                        style: text.bodySmall,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => launchUrl(
                        Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${incident.lat},${incident.lng}'),
                      ),
                      icon: const Icon(Ic.navigate, size: 18),
                      label: const Text('Open in Maps'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Enter(
        index: 2,
        child: SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Eyebrow(reports.length > 1 ? 'What ${reports.length} people reported' : 'What was reported'),
              for (final r in reports) ...[
                Text(r.description, style: text.bodyLarge),
                if (r.area.isNotEmpty) Text(r.area, style: text.bodySmall),
                if (r.photoUrl != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppSpace.radiusSm),
                      child: Image.network(
                        api.mediaUrl(r.photoUrl),
                        height: 170,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      Enter(
        index: 3,
        child: unit.status == 'EN_ROUTE'
            ? SlideToConfirm(
                label: 'Slide when you arrive',
                color: AppColors.ember,
                icon: Ic.flag,
                onConfirmed: () => _do(() => ref.read(apiProvider).arrived(), 'Marked on scene'),
              )
            : SlideToConfirm(
                label: 'Slide when it is resolved',
                color: AppColors.safe,
                icon: Ic.check,
                onConfirmed: () => _do(() => ref.read(apiProvider).completeMission(), 'Mission complete - well done'),
              ),
      ),
      if (linked.isNotEmpty) ...[
        const SizedBox(height: 22),
        const Eyebrow('Roads affected here'),
        for (final road in linked)
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                IconDisc(Ic.road(road.status), AppColors.road(road.status), size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(road.name, style: text.titleSmall),
                      Text('Shown to the public as ${label(road.status).toLowerCase()}', style: text.bodySmall),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _do(() => ref.read(apiProvider).reopenRoad(road.id), '${road.name} marked open'),
                  child: const Text('Mark open'),
                ),
              ],
            ),
          ),
      ],
    ];
  }
}

class _UnitHeader extends StatelessWidget {
  final Unit unit;
  final ValueChanged<bool> onDuty;
  const _UnitHeader({required this.unit, required this.onDuty});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.status(unit.status);
    final text = Theme.of(context).textTheme;
    final headline = switch (unit.status) {
      'EN_ROUTE' => 'On the way',
      'ON_SCENE' => 'On scene',
      'OFFLINE' => 'Off duty',
      _ => 'Available',
    };
    return AnimatedContainer(
      duration: Motion.slow,
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppSpace.radius),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          IconDisc(Ic.unit(unit.type), color, size: 48, solid: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(headline, style: AppType.heading(24, color: color)),
                Text(
                  '${unit.code} - ${label(unit.type)}${unit.zone.isEmpty ? '' : ' - ${unit.zone}'}',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          Column(
            children: [
              Switch(value: unit.onDuty, activeThumbColor: AppColors.safe, onChanged: onDuty),
              Text(unit.onDuty ? 'On duty' : 'Off duty', style: text.labelSmall),
            ],
          ),
        ],
      ),
    );
  }
}
