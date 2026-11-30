import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons.dart';
import '../../core/labels.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';
import '../auth/auth_screens.dart' show BrandMark;
import '../citizen/home_map_screen.dart' show roadsProvider;
import '../citizen/my_reports_screen.dart' show reportProvider;
import 'detail_panel.dart';
import 'dispatcher_providers.dart';
import 'manage_tabs.dart';

/// Dispatcher command center: key figures, live feed, map, detail drawer.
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
        showMessage(
          context,
          'New ${label(event.data['category']).toLowerCase()} report ${event.data['id']} - '
          '${label(event.data['priority']).toLowerCase()} priority',
        );
      }
    });
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final session = ref.watch(sessionProvider);
    const destinations = [(Ic.map, 'Live'), (Ic.units, 'Units'), (Ic.roads, 'Roads'), (Ic.analytics, 'Analytics')];
    final body = switch (_tab) {
      1 => const UnitsTab(),
      2 => const RoadsTab(),
      3 => const AnalyticsTab(),
      _ => _LiveTab(wide: wide),
    };

    return Theme(
      data: AppTheme.dark,
      child: Builder(
        builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  if (wide)
                    Container(
                      width: 84,
                      color: scheme.surfaceContainerLowest,
                      child: Column(
                        children: [
                          const SizedBox(height: 16),
                          const BrandMark(size: 40),
                          const SizedBox(height: 20),
                          for (final (i, (icon, text)) in destinations.indexed)
                            _RailButton(
                              icon: icon,
                              label: text,
                              selected: _tab == i,
                              onTap: () => setState(() => _tab = i),
                            ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Settings',
                            onPressed: () => context.push('/settings'),
                            icon: Icon(Ic.settings, color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        _TopBar(name: session?.user.name, onRefresh: _refreshAll, showSettings: !wide),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: Motion.base,
                            switchInCurve: Motion.ease,
                            child: KeyedSubtree(key: ValueKey(_tab), child: body),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: wide
                ? null
                : NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: (i) => setState(() => _tab = i),
                    destinations: [
                      for (final (icon, text) in destinations) NavigationDestination(icon: Icon(icon), label: text),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _RailButton({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Pressable(
        onTap: onTap,
        radius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: Motion.fast,
          width: 64,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? scheme.surfaceContainerHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Icon(icon, size: 22, color: selected ? scheme.onSurface : scheme.onSurfaceVariant),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  final String? name;
  final VoidCallback onRefresh;
  final bool showSettings;
  const _TopBar({required this.name, required this.onRefresh, required this.showSettings});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = ref.watch(kpisProvider).value;
    String v(String key) => k == null ? '-' : '${k[key]}';
    final scheme = Theme.of(context).colorScheme;
    final figures = [
      (v('active_incidents'), 'active incidents', scheme.onSurface),
      (v('critical_incidents'), 'critical', AppColors.rescue),
      (k == null ? '-' : '${k['available_units']}/${k['total_units']}', 'units free', AppColors.safe),
      (v('blocked_roads'), 'roads blocked', AppColors.amber),
      (v('unverified_reports'), 'to verify', AppColors.river),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outline)),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Command center', style: AppType.heading(20, color: scheme.onSurface)),
              Text(name ?? '', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          const SizedBox(width: 24),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (value, text, color) in figures)
                    Padding(
                      padding: const EdgeInsets.only(right: 26),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          AnimatedSwitcher(
                            duration: Motion.base,
                            transitionBuilder: (child, a) => FadeTransition(
                              opacity: a,
                              child: SlideTransition(
                                position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(a),
                                child: child,
                              ),
                            ),
                            child: Text(
                              value,
                              key: ValueKey(value),
                              style: AppType.figure(26, color: color),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const LiveDot(),
          IconButton(tooltip: 'Refresh', onPressed: onRefresh, icon: const Icon(Ic.refresh, size: 20)),
          if (showSettings)
            IconButton(
              tooltip: 'Settings',
              onPressed: () => context.push('/settings'),
              icon: const Icon(Ic.settings, size: 20),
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
    final incidents = ref.watch(openIncidentsProvider).value ?? const <Incident>[];
    final units = ref.watch(unitsProvider).value ?? const <Unit>[];
    final roads = ref.watch(roadsProvider).value ?? const <RoadSegment>[];
    void selectIncident(Incident i) => ref
        .read(selectionProvider.notifier)
        .select(Selection(reportId: i.reportIds.isEmpty ? null : i.reportIds.first, incidentId: i.id));

    final map = CityMap(
      dark: true,
      incidents: incidents,
      units: units.where((u) => u.onDuty).toList(),
      roads: roads,
      onIncidentTap: selectIncident,
      selectedIncidentId: selection.incidentId,
      center: const LatLng(23.775, 90.40),
      zoom: 12.3,
    );
    final scheme = Theme.of(context).colorScheme;
    if (wide) {
      return Row(
        children: [
          SizedBox(
            width: 380,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(right: BorderSide(color: scheme.outline)),
              ),
              child: const _Feed(),
            ),
          ),
          Expanded(child: map),
          // fixed width; only the content inside slides in
          if (!selection.isEmpty)
            Container(
              width: 440,
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(left: BorderSide(color: scheme.outline)),
              ),
              child: const Enter(offset: 0, child: DetailPanel()),
            ),
        ],
      );
    }
    if (!selection.isEmpty) return const DetailPanel();
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'Feed'),
              Tab(text: 'Map'),
            ],
          ),
          Expanded(
            child: TabBarView(physics: const NeverScrollableScrollPhysics(), children: [const _Feed(), map]),
          ),
        ],
      ),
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
    final scheme = Theme.of(context).colorScheme;
    const tabs = [
      ('OPEN', 'All open'),
      ('SUBMITTED', 'To verify'),
      ('DUPLICATES', 'Duplicates'),
      ('DISPATCHED', 'Dispatched'),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Ic.search, size: 19),
              hintText: 'Search ID, area or words',
              isDense: true,
            ),
            onSubmitted: (q) => ref.read(feedFilterProvider.notifier).set(filter.copyWith(query: q)),
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              for (final (key, text) in tabs)
                Padding(
                  padding: const EdgeInsets.only(right: 6, bottom: 6),
                  child: ChoiceChip(
                    label: Text(text),
                    selected: filter.tab == key,
                    selectedColor: scheme.onSurface,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: filter.tab == key ? scheme.surface : scheme.onSurface,
                    ),
                    onSelected: (_) => ref.read(feedFilterProvider.notifier).set(filter.copyWith(tab: key)),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: AsyncBody(
            feed,
            (reports) => reports.isEmpty
                ? const EmptyState(
                    icon: Ic.check,
                    title: 'Nothing waiting',
                    message: 'New reports appear here the moment they arrive.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                    itemCount: reports.length,
                    itemBuilder: (context, i) => Enter(
                      index: i,
                      child: _FeedCard(reports[i], selected: reports[i].id == selected),
                    ),
                  ),
            onRetry: () => ref.invalidate(feedProvider),
          ),
        ),
      ],
    );
  }
}

class _FeedCard extends ConsumerWidget {
  final Report report;
  final bool selected;
  const _FeedCard(this.report, {required this.selected});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = report;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final color = AppColors.priority(r.priority);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        onTap: () => ref.read(selectionProvider.notifier).select(Selection(reportId: r.id, incidentId: r.incidentId)),
        child: AnimatedContainer(
          duration: Motion.fast,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: selected ? scheme.surfaceContainerHigh : scheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? AppColors.river : scheme.outline, width: selected ? 1.6 : 1),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 5, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                    child: Row(
                      children: [
                        Icon(Ic.category(r.category, filled: true), color: color, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${label(r.category)} - ${r.area.isEmpty ? 'pinned' : r.area}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Text(r.id, style: AppType.code(11.5, color: scheme.onSurfaceVariant)),
                                  Text('  ${ago(r.createdAt)}', style: text.bodySmall),
                                  if (r.duplicateOf != null) ...[
                                    const SizedBox(width: 6),
                                    const Icon(Ic.people, size: 13, color: AppColors.amber),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('${r.priorityScore?.round() ?? '-'}', style: AppType.figure(20, color: color)),
                            Text(label(r.status), style: text.labelSmall),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
