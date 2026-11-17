import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/labels.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';
import '../citizen/home_map_screen.dart' show roadsProvider;
import '../citizen/my_reports_screen.dart' show reportProvider;
import 'detail_panel.dart';
import 'dispatcher_providers.dart';
import 'manage_tabs.dart';

/// Dispatcher command center: KPI strip, live feed, map, detail drawer.
/// Three panes on wide screens (>= 1100 px); one pane at a time on smaller ones.
class CommandCenterScreen extends ConsumerStatefulWidget {
  const CommandCenterScreen({super.key});
  @override
  ConsumerState<CommandCenterScreen> createState() => _CommandCenterScreenState();
}

class _CommandCenterScreenState extends ConsumerState<CommandCenterScreen> {
  int _tab = 0;

  void _refreshAll() {
    ref.invalidate(feedProvider);
    ref.invalidate(openIncidentsProvider);
    ref.invalidate(unitsProvider);
    ref.invalidate(roadsProvider);
    ref.invalidate(kpisProvider);
    final s = ref.read(selectionProvider);
    if (s.incidentId != null) {
      ref.invalidate(incidentDetailProvider(s.incidentId!));
      ref.invalidate(nearestUnitsProvider(s.incidentId!));
    }
    if (s.reportId != null) ref.invalidate(reportProvider(s.reportId!));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveEventsProvider, (_, next) {
      final event = next.value;
      if (event == null) return;
      _refreshAll();
      if (event.type == 'report.created') {
        showMessage(context, 'New ${label(event.data['category'])} report ${event.data['id']}'
            ' - priority ${label(event.data['priority'])}');
      }
    });
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final session = ref.watch(sessionProvider);
    const destinations = [
      (Icons.map, 'Live'),
      (Icons.local_shipping, 'Units'),
      (Icons.add_road, 'Roads'),
      (Icons.insights, 'Analytics'),
    ];
    final body = switch (_tab) {
      1 => const UnitsTab(),
      2 => const RoadsTab(),
      3 => const AnalyticsTab(),
      _ => _LiveTab(wide: wide),
    };

    return Theme(
      data: AppTheme.dark,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('UddharNow Command'),
          actions: [
            const LiveDot(),
            if (session != null) Center(child: Text(session.user.name)),
            IconButton(onPressed: _refreshAll, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
            IconButton(onPressed: () => context.push('/settings'), icon: const Icon(Icons.settings)),
          ],
          bottom: const PreferredSize(preferredSize: Size.fromHeight(52), child: _KpiStrip()),
        ),
        body: wide
            ? Row(children: [
                NavigationRail(
                  selectedIndex: _tab,
                  labelType: NavigationRailLabelType.all,
                  onDestinationSelected: (i) => setState(() => _tab = i),
                  destinations: [
                    for (final (icon, text) in destinations)
                      NavigationRailDestination(icon: Icon(icon), label: Text(text)),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ])
            : body,
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() => _tab = i),
                destinations: [for (final (icon, text) in destinations) NavigationDestination(icon: Icon(icon), label: text)],
              ),
      ),
    );
  }
}

class _KpiStrip extends ConsumerWidget {
  const _KpiStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = ref.watch(kpisProvider).value;
    String v(String key) => k == null ? '-' : '${k[key]}';
    final items = [
      ('Active incidents', v('active_incidents'), AppColors.high),
      ('Critical', v('critical_incidents'), AppColors.critical),
      ('Units free', k == null ? '-' : '${k['available_units']}/${k['total_units']}', AppColors.clear),
      ('Blocked roads', v('blocked_roads'), AppColors.critical),
      ('Unverified', v('unverified_reports'), AppColors.low),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          for (final (text, value, color) in items)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: color, width: 3)),
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
              ),
              child: Row(children: [
                Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(width: 6),
                Text(text, style: const TextStyle(fontSize: 12)),
              ]),
            ),
        ],
      ),
    );
  }
}

class _LiveTab extends ConsumerWidget {
  final bool wide;
  const _LiveTab({required this.wide});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(selectionProvider);
    final incidents = ref.watch(openIncidentsProvider).value ?? const [];
    final units = ref.watch(unitsProvider).value ?? const [];
    final roads = ref.watch(roadsProvider).value ?? const [];
    void selectIncident(Incident i) => ref
        .read(selectionProvider.notifier)
        .select(Selection(reportId: i.reportIds.isEmpty ? null : i.reportIds.first, incidentId: i.id));

    final map = CityMap(
      dark: true,
      incidents: incidents,
      units: units.where((u) => u.onDuty).toList(),
      roads: roads,
      onIncidentTap: selectIncident,
      center: const LatLng(23.775, 90.40),
      zoom: 12,
    );
    if (wide) {
      return Row(children: [
        const SizedBox(width: 360, child: _Feed()),
        const VerticalDivider(width: 1),
        Expanded(child: map),
        if (!selection.isEmpty) ...[
          const VerticalDivider(width: 1),
          const SizedBox(width: 420, child: DetailPanel()),
        ],
      ]);
    }
    // Narrow: feed and map as tabs; the drawer opens as a full page.
    if (!selection.isEmpty) return const DetailPanel();
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        const TabBar(tabs: [Tab(text: 'Feed'), Tab(text: 'Map')]),
        Expanded(child: TabBarView(physics: const NeverScrollableScrollPhysics(), children: [const _Feed(), map])),
      ]),
    );
  }
}

class _Feed extends ConsumerWidget {
  const _Feed();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(feedFilterProvider);
    final feed = ref.watch(feedProvider);
    final selected = ref.watch(selectionProvider).reportId;
    const tabs = [('OPEN', 'All open'), ('SUBMITTED', 'Unverified'), ('DUPLICATES', 'Duplicates'), ('DISPATCHED', 'Dispatched')];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search ID, area or text', isDense: true),
          onSubmitted: (q) => ref.read(feedFilterProvider.notifier).set(filter.copyWith(query: q)),
        ),
      ),
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(6), children: [
          for (final (key, text) in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(text),
                selected: filter.tab == key,
                onSelected: (_) => ref.read(feedFilterProvider.notifier).set(filter.copyWith(tab: key)),
              ),
            ),
        ]),
      ),
      Expanded(
        child: AsyncBody(
          feed,
          (reports) => reports.isEmpty
              ? const Center(child: Text('Nothing here right now.'))
              : ListView.builder(
                  itemCount: reports.length,
                  itemBuilder: (context, i) => _FeedCard(reports[i], selected: reports[i].id == selected),
                ),
          onRetry: () => ref.invalidate(feedProvider),
        ),
      ),
    ]);
  }
}

class _FeedCard extends ConsumerWidget {
  final Report report;
  final bool selected;
  const _FeedCard(this.report, {required this.selected});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = report;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? AppColors.low : AppColors.priority(r.priority), width: selected ? 2 : 1),
      ),
      child: ListTile(
        onTap: () => ref.read(selectionProvider.notifier).select(Selection(reportId: r.id, incidentId: r.incidentId)),
        leading: Icon(categoryIcon(r.category), color: AppColors.priority(r.priority)),
        title: Text('${label(r.category)} - ${r.area.isEmpty ? r.id : r.area}', maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${r.id} - ${ago(r.createdAt)}${r.duplicateOf != null ? ' - possible duplicate' : ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          PriorityBadge(r.priority),
          const SizedBox(height: 2),
          Text(label(r.status), style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }
}
