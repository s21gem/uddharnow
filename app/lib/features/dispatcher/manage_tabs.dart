import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/icons.dart';
import '../../core/labels.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../citizen/home_map_screen.dart' show roadsProvider;
import 'dispatcher_providers.dart';

class UnitsTab extends ConsumerWidget {
  const UnitsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitsProvider);
    final api = ref.watch(apiProvider);
    Future<void> act(Future<void> Function() action, String done) async {
      if (await runAction(context, action, success: done)) ref.invalidate(unitsProvider);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addUnit(context, ref),
        icon: const Icon(Ic.plus),
        label: const Text('Add unit'),
      ),
      body: AsyncBody(
        units,
        (rows) => SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 80),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Code')),
                DataColumn(label: Text('Type')),
                DataColumn(label: Text('Zone')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('On duty')),
                DataColumn(label: Text('Incident')),
                DataColumn(label: Text('')),
              ],
              rows: [
                for (final u in rows)
                  DataRow(
                    cells: [
                      DataCell(Text(u.code, style: const TextStyle(fontWeight: FontWeight.bold))),
                      DataCell(Text(label(u.type))),
                      DataCell(Text(u.zone)),
                      DataCell(StatusBadge(u.status)),
                      DataCell(Icon(u.onDuty ? Ic.check : Ic.close, size: 18)),
                      DataCell(Text(u.currentIncidentId ?? '')),
                      DataCell(
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Change zone',
                              icon: const Icon(Ic.edit, size: 18),
                              onPressed: () async {
                                final zone = await askText(context, 'Zone for ${u.code}', hint: u.zone);
                                if (zone != null) await act(() => api.updateUnit(u.id, {'zone': zone}), 'Saved');
                              },
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(Ic.trash, size: 18),
                              onPressed: u.currentIncidentId != null
                                  ? null
                                  : () async {
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (c) => AlertDialog(
                                          title: Text('Delete unit ${u.code}?'),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(c, false),
                                              child: const Text('Cancel'),
                                            ),
                                            FilledButton(
                                              onPressed: () => Navigator.pop(c, true),
                                              child: const Text('Delete'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (ok == true) await act(() => api.deleteUnit(u.id), 'Deleted ${u.code}');
                                    },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        onRetry: () => ref.invalidate(unitsProvider),
      ),
    );
  }

  Future<void> _addUnit(BuildContext context, WidgetRef ref) async {
    final meta = await ref.read(metaProvider.future);
    if (!context.mounted) return;
    final code = TextEditingController();
    String type = meta.unitTypes.first;
    Area area = meta.areas.first;
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('New unit'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: code,
                decoration: const InputDecoration(labelText: 'Code, e.g. F-05'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Type'),
                items: [for (final t in meta.unitTypes) DropdownMenuItem(value: t, child: Text(label(t)))],
                onChanged: (v) => setState(() => type = v!),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<Area>(
                initialValue: area,
                decoration: const InputDecoration(labelText: 'Base area'),
                items: [for (final a in meta.areas) DropdownMenuItem(value: a, child: Text(a.name))],
                onChanged: (v) => setState(() => area = v!),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (saved != true || !context.mounted) return;
    if (await runAction(
      context,
      () => ref.read(apiProvider).addUnit({
        'unit_code': code.text,
        'unit_type': type,
        'lat': area.lat,
        'lng': area.lng,
        'zone': area.name,
      }),
      success: 'Unit added',
    )) {
      ref.invalidate(unitsProvider);
    }
  }
}

class RoadsTab extends ConsumerWidget {
  const RoadsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roads = ref.watch(roadsProvider);
    final api = ref.watch(apiProvider);
    Future<void> act(Future<void> Function() action, String done) async {
      if (await runAction(context, action, success: done)) ref.invalidate(roadsProvider);
    }

    return AsyncBody(roads, (rows) {
      if (rows.isEmpty) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No road problems yet. Roads appear here when a verified report or the crowd marks them.',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final road in rows)
            Card(
              child: ListTile(
                leading: Icon(Ic.roads, color: AppColors.road(road.status)),
                title: Text(road.name),
                subtitle: Text(
                  '${road.id}${road.override != null ? ' - dispatcher override' : ''}'
                  '${road.linkedIncidentId != null ? ' - incident ${road.linkedIncidentId}' : ''}',
                ),
                trailing: Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppBadge(label(road.status), AppColors.road(road.status)),
                    PopupMenuButton<String>(
                      onSelected: (s) => switch (s) {
                        'REOPEN' => act(() => api.reopenRoad(road.id), 'Reopened'),
                        'CLEAR_OVERRIDE' => act(() => api.clearOverride(road.id), 'Override removed'),
                        _ => act(() => api.overrideRoad(road.id, s), 'Set to ${label(s)}'),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'BLOCKED', child: Text('Close to traffic')),
                        PopupMenuItem(value: 'PARTIAL', child: Text('Partly passable')),
                        PopupMenuItem(value: 'CLEAR', child: Text('Force clear')),
                        PopupMenuItem(value: 'CLEAR_OVERRIDE', child: Text('Remove override')),
                        PopupMenuItem(value: 'REOPEN', child: Text('Reopen')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }, onRetry: () => ref.invalidate(roadsProvider));
  }
}

class AnalyticsTab extends ConsumerWidget {
  const AnalyticsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(summaryProvider);
    final api = ref.watch(apiProvider);
    final token = ref.watch(sessionProvider)?.token;
    return AsyncBody(summary, (s) {
      final kpis = Map<String, dynamic>.from(s['kpis'] as Map);
      final times = Map<String, dynamic>.from(s['response_minutes'] as Map);
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _Tile('Reports', '${kpis['reports_total']}'),
              _Tile('Active incidents', '${kpis['active_incidents']}'),
              _Tile('Critical now', '${kpis['critical_incidents']}'),
              _Tile(
                'Median time to resolve',
                times['report_to_resolve']['median'] == null
                    ? '-'
                    : '${(times['report_to_resolve']['median'] as num).round()} min',
              ),
            ],
          ),
          const SizedBox(height: 24),
          _Bars('Reports by category', Map<String, dynamic>.from(s['reports_by_category'] as Map)),
          const SizedBox(height: 24),
          _Bars('Reports by status', Map<String, dynamic>.from(s['reports_by_status'] as Map)),
          const SizedBox(height: 24),
          Text('Response times (minutes)', style: Theme.of(context).textTheme.titleMedium),
          DataTable(
            columns: const [
              DataColumn(label: Text('Stage')),
              DataColumn(label: Text('Count'), numeric: true),
              DataColumn(label: Text('Median'), numeric: true),
              DataColumn(label: Text('Mean'), numeric: true),
              DataColumn(label: Text('90th pct'), numeric: true),
            ],
            rows: [
              for (final e in times.entries)
                DataRow(
                  cells: [
                    DataCell(Text(label(e.key.toUpperCase()))),
                    DataCell(Text('${e.value['count']}')),
                    DataCell(Text('${e.value['median'] ?? '-'}')),
                    DataCell(Text('${e.value['mean'] ?? '-'}')),
                    DataCell(Text('${e.value['p90'] ?? '-'}')),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text('Export', style: Theme.of(context).textTheme.titleMedium),
          Wrap(
            spacing: 8,
            children: [
              for (final table in const ['reports', 'incidents', 'units', 'road_segments'])
                OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri.parse('${api.csvUrl(table)}?token=$token')),
                  icon: const Icon(Ic.download),
                  label: Text('$table.csv'),
                ),
            ],
          ),
        ],
      );
    }, onRetry: () => ref.invalidate(summaryProvider));
  }
}

class _Tile extends StatelessWidget {
  final String title, value;
  const _Tile(this.title, this.value);
  @override
  Widget build(BuildContext context) => Container(
    width: 200,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: AppType.figure(30, color: Theme.of(context).colorScheme.onSurface)),
        Text(title, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );
}

/// Bar per label, largest first, with count and percentage.
class _Bars extends StatelessWidget {
  final String title;
  final Map<String, dynamic> data; // label -> {count, percent}
  const _Bars(this.title, this.data);

  @override
  Widget build(BuildContext context) {
    final rows = data.entries.toList();
    final top = rows.isEmpty
        ? 1
        : rows.map((e) => (e.value['count'] as num).toDouble()).reduce((a, b) => a > b ? a : b);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final e in rows)
          Tooltip(
            message: '${label(e.key)}: ${e.value['count']} (${e.value['percent']}%)',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(label(e.key), style: TextStyle(color: ink)),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, size) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 16,
                          width: size.maxWidth * ((e.value['count'] as num) / top),
                          decoration: const BoxDecoration(
                            color: AppColors.low,
                            borderRadius: BorderRadius.horizontal(right: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: Text(
                      '  ${e.value['count']}  (${e.value['percent']}%)',
                      style: TextStyle(color: ink, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
