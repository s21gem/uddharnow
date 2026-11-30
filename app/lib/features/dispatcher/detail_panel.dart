import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons.dart';
import '../../core/labels.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../citizen/home_map_screen.dart' show roadsProvider;
import '../citizen/my_reports_screen.dart' show reportProvider;
import 'dispatcher_providers.dart';

/// Right-hand drawer: a report awaiting triage, or an incident with its reports.
class DetailPanel extends ConsumerWidget {
  const DetailPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(selectionProvider);
    if (selection.isEmpty) {
      return const Center(
        child: Text('Select a report or incident', style: TextStyle(color: Colors.grey)),
      );
    }
    final close = Align(
      alignment: Alignment.topRight,
      child: IconButton(onPressed: () => ref.read(selectionProvider.notifier).clear(), icon: const Icon(Ic.close)),
    );
    if (selection.incidentId != null) {
      return Column(
        children: [
          close,
          Expanded(child: _IncidentView(selection.incidentId!)),
        ],
      );
    }
    return Column(
      children: [
        close,
        Expanded(child: _ReportView(selection.reportId!)),
      ],
    );
  }
}

Widget _photo(WidgetRef ref, Report r) => r.photoUrl == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(ref.read(apiProvider).mediaUrl(r.photoUrl), height: 160, fit: BoxFit.cover),
        ),
      );

class _ReportView extends ConsumerWidget {
  final String reportId;
  const _ReportView(this.reportId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(reportProvider(reportId));
    final api = ref.watch(apiProvider);
    return AsyncBody(value, (r) {
      Future<void> act(Future<void> Function() action, String done) async {
        if (await runAction(context, action, success: done)) {
          ref.invalidate(reportProvider(reportId));
          ref.invalidate(feedProvider);
        }
      }

      return ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          Text('${label(r.category)} report', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusBadge(r.status),
              PriorityBadge(r.priority),
              AppBadge('Score ${r.priorityScore?.toStringAsFixed(0) ?? '-'}', AppColors.inkFaint),
              if (r.roadImpact != 'NONE')
                AppBadge('Road ${label(r.roadImpact)}', AppColors.road(r.roadImpact), icon: Ic.roads),
            ],
          ),
          _photo(ref, r),
          const SizedBox(height: 8),
          Text(r.description),
          const SizedBox(height: 6),
          Text(
            '${r.area.isEmpty ? '' : '${r.area} - '}${r.lat.toStringAsFixed(5)}, ${r.lng.toStringAsFixed(5)}',
            style: const TextStyle(color: Colors.grey),
          ),
          Text(r.reporter == null ? 'Guest report' : 'Reporter: ${r.reporter!['name']} (${r.reporter!['contact']})'),
          for (final step in r.history.where((h) => h.action == 'PRIORITY').take(1))
            Text('Triage: ${step.note}', style: const TextStyle(color: Colors.grey)),
          if (r.duplicateOf != null)
            Card(
              color: AppColors.medium.withValues(alpha: 0.15),
              child: ListTile(
                leading: const Icon(Ic.merge),
                title: Text('Possible duplicate of ${r.duplicateOf}'),
                subtitle: const Text('Same category within 150 m and 30 minutes'),
                trailing: r.duplicateOf!.startsWith('INC-') && r.isOpen
                    ? TextButton(
                        onPressed: () => act(() => api.merge(r.id, r.duplicateOf!), 'Merged into ${r.duplicateOf}'),
                        child: const Text('Merge'),
                      )
                    : null,
              ),
            ),
          const SizedBox(height: 12),
          if (r.status == 'SUBMITTED') ...[
            FilledButton.icon(
              onPressed: () async {
                await act(() async {
                  final incident = await api.verify(r.id);
                  ref.read(selectionProvider.notifier).select(Selection(reportId: r.id, incidentId: incident.id));
                }, 'Verified');
              },
              icon: const Icon(Ic.verify),
              label: const Text('Verify and open incident'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final reason = await askText(
                  context,
                  'Reason for rejecting',
                  hint: 'e.g. duplicate, prank, not urgent',
                  minLength: 3,
                );
                if (reason != null) await act(() => api.reject(r.id, reason), 'Rejected');
              },
              icon: const Icon(Ic.reject),
              label: const Text('Reject / spam'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final id = await askText(context, 'Merge into incident', hint: 'INC-0001', minLength: 5);
                if (id != null) await act(() => api.merge(r.id, id.toUpperCase()), 'Merged');
              },
              icon: const Icon(Ic.merge),
              label: const Text('Merge into an incident...'),
            ),
          ],
          if (r.incidentId != null)
            TextButton(
              onPressed: () =>
                  ref.read(selectionProvider.notifier).select(Selection(reportId: r.id, incidentId: r.incidentId)),
              child: Text('Open incident ${r.incidentId}'),
            ),
        ],
      );
    }, onRetry: () => ref.invalidate(reportProvider(reportId)));
  }
}

class _IncidentView extends ConsumerWidget {
  final String incidentId;
  const _IncidentView(this.incidentId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(incidentDetailProvider(incidentId));
    final api = ref.watch(apiProvider);
    final roads = ref.watch(roadsProvider).value ?? const [];
    return AsyncBody(value, (incident) {
      Future<void> act(Future<void> Function() action, String done) async {
        if (await runAction(context, action, success: done)) {
          ref.invalidate(incidentDetailProvider(incidentId));
          ref.invalidate(nearestUnitsProvider(incidentId));
          ref.invalidate(openIncidentsProvider);
          ref.invalidate(feedProvider);
          ref.invalidate(unitsProvider);
        }
      }

      final linked = roads.where((r) => incident.roadSegmentIds.contains(r.id)).toList();
      final open = incident.status == 'VERIFIED' || incident.status == 'DISPATCHED';
      return ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          Text('${label(incident.category)} incident', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              StatusBadge(incident.status),
              PriorityBadge(incident.priority),
              if (incident.reportCount > 1)
                AppBadge('${incident.reportCount} reports merged', AppColors.inkFaint, icon: Ic.people),
            ],
          ),
          if (open) ...[
            const SizedBox(height: 12),
            const Text('Set priority', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'LOW', label: Text('Low')),
                ButtonSegment(value: 'MEDIUM', label: Text('Med')),
                ButtonSegment(value: 'HIGH', label: Text('High')),
                ButtonSegment(value: 'CRITICAL', label: Text('Critical')),
              ],
              selected: {incident.priority},
              onSelectionChanged: (s) => act(() => api.setPriority(incident.id, s.first), 'Priority set'),
            ),
          ],
          const Divider(height: 24),
          Text('Reports (${incident.reports.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final r in incident.reports)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: r.photoUrl == null
                  ? const Icon(Ic.note)
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.network(api.mediaUrl(r.photoUrl), width: 48, height: 48, fit: BoxFit.cover),
                    ),
              title: Text(r.description, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${r.id} - ${ago(r.createdAt)}'),
            ),
          if (linked.isNotEmpty) ...[
            const Divider(height: 24),
            const Text('Affected roads', style: TextStyle(fontWeight: FontWeight.w600)),
            for (final road in linked)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Ic.roads, color: AppColors.road(road.status)),
                title: Text(road.name),
                subtitle: Text(label(road.status)),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Change road status',
                  onSelected: (s) => s == 'REOPEN'
                      ? act(() => api.reopenRoad(road.id), 'Road reopened')
                      : act(() => api.overrideRoad(road.id, s), 'Road set to ${label(s)}'),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'BLOCKED', child: Text('Closed to traffic')),
                    PopupMenuItem(value: 'PARTIAL', child: Text('Partly passable')),
                    PopupMenuItem(value: 'REOPEN', child: Text('Reopen')),
                  ],
                ),
              ),
          ],
          const Divider(height: 24),
          if (incident.status == 'VERIFIED') _UnitPicker(incident, act),
          if (incident.status == 'DISPATCHED') ...[
            Text(
              'Unit ${(ref.watch(unitsProvider).value ?? const <Unit>[]).where((u) => u.id == incident.assignedUnitId).map((u) => u.code).firstOrNull ?? incident.assignedUnitId} is on the way',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => act(() => api.recall(incident.id), 'Unit recalled'),
              icon: const Icon(Ic.recall),
              label: const Text('Recall unit'),
            ),
          ],
          if (open) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.clear),
              onPressed: () => act(() => api.resolve(incident.id), 'Incident resolved'),
              icon: const Icon(Ic.check),
              label: const Text('Mark resolved'),
            ),
          ],
          const SizedBox(height: 24),
        ],
      );
    }, onRetry: () => ref.invalidate(incidentDetailProvider(incidentId)));
  }
}

class _UnitPicker extends ConsumerWidget {
  final Incident incident;
  final Future<void> Function(Future<void> Function(), String) act;
  const _UnitPicker(this.incident, this.act);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(nearestUnitsProvider(incident.id));
    final api = ref.watch(apiProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Nearest available units', style: TextStyle(fontWeight: FontWeight.w600)),
        AsyncBody(value, (rows) {
          if (rows.isEmpty) {
            return const Padding(padding: EdgeInsets.all(8), child: Text('No suitable unit is free right now.'));
          }
          return Column(
            children: [
              for (final (i, (unit, metres)) in rows.indexed)
                Card(
                  color: i == 0 ? AppColors.clear.withValues(alpha: 0.12) : null,
                  child: ListTile(
                    leading: Icon(unit.type == 'AMBULANCE' ? Ic.unit('AMBULANCE') : Ic.unit('FIRE_ENGINE')),
                    title: Text('${unit.code} - ${label(unit.type)}${i == 0 ? '  (nearest)' : ''}'),
                    subtitle: Text('${km(metres)} straight line - ${unit.zone}'),
                    trailing: FilledButton(
                      onPressed: () => act(() => api.assign(incident.id, unit.id), '${unit.code} dispatched'),
                      child: const Text('Assign'),
                    ),
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }
}
