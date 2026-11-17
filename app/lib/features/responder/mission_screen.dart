import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/labels.dart';
import '../../core/location.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';
import '../citizen/home_map_screen.dart' show roadsProvider;

final missionProvider =
    FutureProvider.autoDispose<(Unit, Incident?, List<Report>)>((ref) => ref.watch(apiProvider).myMission());

/// Field responder: duty switch, current mission, status steps.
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

  /// While on a mission, send the unit's position every 15 seconds (RT-4).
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
      if (type.startsWith('unit.') || type.startsWith('mission.') || type.startsWith('incident.') || type == 'reconnected') {
        ref.invalidate(missionProvider);
      }
      if (type.startsWith('road.')) ref.invalidate(roadsProvider);
    });
    final value = ref.watch(missionProvider);
    final api = ref.watch(apiProvider);
    final roads = ref.watch(roadsProvider).value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('My mission'), actions: [
        const LiveDot(),
        IconButton(onPressed: () => context.push('/route'), icon: const Icon(Icons.alt_route), tooltip: 'Safe route'),
        IconButton(onPressed: () => context.push('/settings'), icon: const Icon(Icons.settings)),
      ]),
      body: AsyncBody(value, (data) {
        final (unit, incident, reports) = data;
        WidgetsBinding.instance.addPostFrameCallback((_) => _syncLocationSharing(unit));
        final linkedRoads = roads.where((r) => incident?.roadSegmentIds.contains(r.id) ?? false).toList();
        return ListView(padding: const EdgeInsets.all(16), children: [
          Card(
            child: SwitchListTile(
              secondary: CircleAvatar(
                  backgroundColor: AppColors.status(unit.status), child: const Icon(Icons.fire_truck, color: Colors.white)),
              title: Text('${unit.code} - ${label(unit.type)}'),
              subtitle: Text('${label(unit.status)}${unit.zone.isEmpty ? '' : ' - ${unit.zone}'}'),
              value: unit.onDuty,
              onChanged: (on) => _do(() => api.setDuty(on), on ? 'You are on duty' : 'You are off duty'),
            ),
          ),
          const SizedBox(height: 8),
          if (incident == null)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(children: [
                  Icon(Icons.hourglass_empty, size: 40),
                  SizedBox(height: 8),
                  Text('No active mission. New assignments appear here instantly.', textAlign: TextAlign.center),
                ]),
              ),
            )
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(categoryIcon(incident.category), color: AppColors.priority(incident.priority), size: 32),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text('${incident.id} - ${label(incident.category)}',
                            style: Theme.of(context).textTheme.titleMedium)),
                    PriorityBadge(incident.priority),
                  ]),
                  const SizedBox(height: 8),
                  for (final r in reports) ...[
                    Text('- ${r.description}'),
                    if (r.photoUrl != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(api.mediaUrl(r.photoUrl), height: 140, fit: BoxFit.cover)),
                      ),
                  ],
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 180,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: CityMap(
                        center: LatLng(incident.lat, incident.lng),
                        zoom: 15,
                        incidents: [incident],
                        units: [unit],
                        roads: roads,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse(
                        'https://www.google.com/maps/dir/?api=1&destination=${incident.lat},${incident.lng}')),
                    icon: const Icon(Icons.navigation),
                    label: const Text('Open in Maps'),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            _stepButton('1. En route', unit.status == 'EN_ROUTE', null),
            _stepButton('2. Arrived on scene', unit.status == 'ON_SCENE',
                unit.status == 'EN_ROUTE' ? () => _do(api.arrived, 'Marked on scene') : null),
            _stepButton('3. Mission complete', false, () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Mark the incident resolved?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Resolved')),
                  ],
                ),
              );
              if (ok == true) await _do(api.completeMission, 'Mission complete');
            }),
            for (final road in linkedRoads.where((r) => r.status != 'CLEAR'))
              ListTile(
                leading: Icon(Icons.add_road, color: AppColors.road(road.status)),
                title: Text(road.name),
                subtitle: Text('Shown as ${label(road.status)}'),
                trailing: TextButton(
                  onPressed: () => _do(() => api.reopenRoad(road.id), '${road.name} marked open'),
                  child: const Text('Mark reopened'),
                ),
              ),
          ],
        ]);
      }, onRetry: () => ref.invalidate(missionProvider)),
    );
  }

  Widget _stepButton(String text, bool current, VoidCallback? onPressed) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: current ? AppColors.high : null,
            // The current step cannot be pressed again but must still stand out.
            disabledBackgroundColor: current ? AppColors.high : null,
            disabledForegroundColor: current ? Colors.white : null,
          ),
          onPressed: onPressed,
          child: Text(current ? '$text (now)' : text, style: const TextStyle(fontSize: 16)),
        ),
      );
}
