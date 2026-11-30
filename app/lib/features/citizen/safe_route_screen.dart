import 'dart:async';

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
import 'home_map_screen.dart' show roadsProvider;

const _modes = [('CAR', 'Car'), ('BUS', 'Bus'), ('RICKSHAW_BIKE', 'Rickshaw'), ('WALK', 'Walk')];

/// Origin to destination by travel mode, avoiding closed and slow roads.
class SafeRouteScreen extends ConsumerStatefulWidget {
  final Place? destination;
  const SafeRouteScreen({super.key, this.destination});
  @override
  ConsumerState<SafeRouteScreen> createState() => _SafeRouteScreenState();
}

class _SafeRouteScreenState extends ConsumerState<SafeRouteScreen> {
  final _map = MapController();
  Place? _from; // null = my location
  Place? _to;
  LatLng? _gps;
  String _mode = 'CAR';
  RouteResult? _result;
  int _selected = 0;
  bool _busy = false;
  String? _error;
  String? _picking; // 'from' or 'to' while choosing on the map

  @override
  void initState() {
    super.initState();
    _to = widget.destination;
    currentPosition().then((p) {
      if (mounted && p != null && insideDhaka(p)) setState(() => _gps = p);
    });
  }

  LatLng? get _origin => _from != null ? LatLng(_from!.lat, _from!.lng) : _gps;
  List<RouteResult> get _routes => _result == null ? const [] : [_result!, ..._result!.alternatives];
  RouteResult? get _shown => _routes.isEmpty ? null : _routes[_selected.clamp(0, _routes.length - 1)];

  Future<void> _find() async {
    final origin = _origin;
    if (origin == null || _to == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(apiProvider)
          .safeRoute(origin.latitude, origin.longitude, _to!.lat, _to!.lng, _mode);
      if (!mounted) return;
      setState(() {
        _result = result;
        _selected = 0;
      });
      _fit(result);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fit(RouteResult route) {
    final points = [for (final p in route.polyline) ll(p)];
    if (points.length < 2) return;
    _map.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(points), padding: const EdgeInsets.all(56)));
  }

  Future<void> _choose(String which) async {
    final place = await showModalBottomSheet<Place>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PlaceSearchSheet(
        title: which == 'from' ? 'Start from' : 'Where to?',
        near: _origin,
        offerMyLocation: which == 'from' && _gps != null,
      ),
    );
    if (!mounted || place == null) return;
    if (place.kind == '_map') {
      setState(() => _picking = which);
      return;
    }
    setState(() {
      if (which == 'from') {
        _from = place.kind == '_me' ? null : place;
      } else {
        _to = place;
      }
    });
    _find();
  }

  Future<void> _pickOnMap(LatLng point) async {
    final which = _picking;
    if (which == null) return;
    setState(() => _picking = null);
    var name = 'Dropped pin';
    try {
      name = await ref.read(apiProvider).placeName(point.latitude, point.longitude);
    } catch (_) {}
    final place = Place(name: name, kind: 'pin', lat: point.latitude, lng: point.longitude);
    setState(() => which == 'from' ? _from = place : _to = place);
    _find();
  }

  void _swap() {
    if (_to == null) return;
    setState(() {
      final oldFrom =
          _from ??
          (_gps == null ? null : Place(name: 'My location', kind: 'pin', lat: _gps!.latitude, lng: _gps!.longitude));
      _from = _to;
      _to = oldFrom;
    });
    _find();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveEventsProvider, (_, next) {
      if ((next.value?.type ?? '').startsWith('road.')) {
        ref.invalidate(roadsProvider);
        if (_result != null) _find(); // a road changed: recompute the route
      }
    });
    final roads = ref.watch(roadsProvider).value ?? const <RoadSegment>[];
    final wide = MediaQuery.sizeOf(context).width >= 920;
    final shown = _shown;
    final others = [
      for (final (i, r) in _routes.indexed)
        if (i != _selected) r,
    ];

    final map = Stack(
      children: [
        CityMap(
          controller: _map,
          roads: roads,
          route: shown,
          otherRoutes: others,
          origin: _origin,
          pin: _to == null ? null : LatLng(_to!.lat, _to!.lng),
          center: _origin ?? dhakaCentre,
          zoom: 13,
          onMapTap: _picking == null ? null : _pickOnMap,
        ),
        if (_picking != null)
          Positioned(
            left: 16,
            right: 16,
            top: wide ? 16 : null,
            bottom: wide ? null : 24,
            child: Enter(
              child: SurfaceCard(
                color: AppColors.ink,
                borderColor: AppColors.ink,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Ic.pin, color: Colors.white, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Tap the map to set your ${_picking == 'from' ? 'start' : 'destination'}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _picking = null),
                      child: const Text('Cancel', style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );

    final planner = _Planner(
      fromLabel: _from?.name ?? (_gps == null ? 'Choose a start' : 'My location'),
      fromIsMe: _from == null && _gps != null,
      toLabel: _to?.name,
      mode: _mode,
      onFrom: () => _choose('from'),
      onTo: () => _choose('to'),
      onSwap: _swap,
      onMode: (m) {
        setState(() => _mode = m);
        _find();
      },
    );

    final results = _Results(
      busy: _busy,
      error: _error,
      routes: _routes,
      selected: _selected,
      hasEnds: _origin != null && _to != null,
      onSelect: (i) {
        setState(() => _selected = i);
        _fit(_routes[i]);
      },
      onRetry: _find,
    );

    if (wide) {
      return Scaffold(
        appBar: AppBar(title: const Text('Safe route'), actions: const [LiveDot()]),
        body: Row(
          children: [
            SizedBox(
              width: 420,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [planner, const SizedBox(height: 14), results],
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.only(topLeft: Radius.circular(24)),
                child: map,
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: map),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _BackButton(onTap: () => context.canPop() ? context.pop() : context.go('/')),
                  const SizedBox(width: 10),
                  Expanded(child: planner),
                ],
              ),
            ),
          ),
          if (_routes.isNotEmpty || _busy || _error != null)
            DraggableScrollableSheet(
              initialChildSize: 0.36,
              minChildSize: 0.18,
              maxChildSize: 0.85,
              builder: (context, scroll) => DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  boxShadow: const [BoxShadow(blurRadius: 24, color: Color(0x22000000), offset: Offset(0, -4))],
                ),
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.outline,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    results,
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  final VoidCallback onTap;
  const _BackButton({required this.onTap});
  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    radius: BorderRadius.circular(999),
    child: Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        shape: BoxShape.circle,
        boxShadow: const [BoxShadow(blurRadius: 14, color: Color(0x1F000000), offset: Offset(0, 3))],
      ),
      child: const Icon(Ic.back, size: 20),
    ),
  );
}

/// From / To fields with a swap button, and the travel mode switch.
class _Planner extends StatelessWidget {
  final String fromLabel;
  final bool fromIsMe;
  final String? toLabel;
  final String mode;
  final VoidCallback onFrom, onTo, onSwap;
  final ValueChanged<String> onMode;
  const _Planner({
    required this.fromLabel,
    required this.fromIsMe,
    required this.toLabel,
    required this.mode,
    required this.onFrom,
    required this.onTo,
    required this.onSwap,
    required this.onMode,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppSpace.radius),
        boxShadow: const [BoxShadow(blurRadius: 18, color: Color(0x1F000000), offset: Offset(0, 4))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Column(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: AppColors.river,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.river.withValues(alpha: 0.3), width: 3),
                    ),
                  ),
                  Container(width: 2, height: 26, color: scheme.outline),
                  const Icon(Ic.pin, size: 16, color: AppColors.rescue),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  children: [
                    _Field(text: fromLabel, hint: 'Choose a start', strong: !fromIsMe, onTap: onFrom),
                    Divider(height: 10, color: scheme.outline),
                    _Field(text: toLabel, hint: 'Where to?', strong: true, onTap: onTo),
                  ],
                ),
              ),
              IconButton(tooltip: 'Swap start and destination', onPressed: onSwap, icon: const Icon(Ic.swap, size: 20)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (value, name) in _modes)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _ModeTab(
                      icon: Ic.mode(value),
                      label: name,
                      selected: mode == value,
                      onTap: () => onMode(value),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String? text;
  final String hint;
  final bool strong;
  final VoidCallback onTap;
  const _Field({required this.text, required this.hint, required this.strong, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            text ?? hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text == null
                ? t.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)
                : (strong ? t.titleMedium : t.bodyLarge),
          ),
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ModeTab({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.surface : scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: Pressable(
        onTap: onTap,
        radius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.ease,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? scheme.onSurface : scheme.surfaceContainerHigh.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: fg),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Route options to compare, then turn-by-turn directions for the chosen one.
class _Results extends StatelessWidget {
  final bool busy;
  final String? error;
  final List<RouteResult> routes;
  final int selected;
  final bool hasEnds;
  final ValueChanged<int> onSelect;
  final VoidCallback onRetry;
  const _Results({
    required this.busy,
    required this.error,
    required this.routes,
    required this.selected,
    required this.hasEnds,
    required this.onSelect,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (busy && routes.isEmpty) {
      return const Column(
        children: [
          Skeleton(height: 92, radius: AppSpace.radius),
          SizedBox(height: 12),
          SkeletonList(rows: 3),
        ],
      );
    }
    if (error != null && routes.isEmpty) {
      return EmptyState(
        icon: Ic.roads,
        title: 'No route found',
        message: error!,
        action: OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Ic.refresh, size: 18),
          label: const Text('Try again'),
        ),
      );
    }
    if (routes.isEmpty) {
      return EmptyState(
        icon: Ic.route,
        title: hasEnds ? 'Finding your route' : 'Plan a safe trip',
        message:
            'Pick where you are going. Routes skip roads that are closed by fire, flooding or accidents, '
            'and slow down for roads that are only partly passable.',
      );
    }
    final shown = routes[selected.clamp(0, routes.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: routes.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => Enter(
              index: i,
              child: _RouteCard(route: routes[i], best: i == 0, selected: i == selected, onTap: () => onSelect(i)),
            ),
          ),
        ),
        if (shown.trafficFactor > 1.05) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Ic.clock, size: 16, color: AppColors.amber),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Includes Dhaka traffic at this hour (about ${shown.trafficFactor}x slower than free-flowing roads).',
                  style: text.bodySmall,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        const Eyebrow('Directions'),
        for (final (i, step) in shown.steps.indexed)
          Enter(
            index: i,
            child: _StepRow(step: step, last: i == shown.steps.length - 1),
          ),
      ],
    );
  }
}

class _RouteCard extends StatelessWidget {
  final RouteResult route;
  final bool best;
  final bool selected;
  final VoidCallback onTap;
  const _RouteCard({required this.route, required this.best, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.base,
        curve: Motion.ease,
        width: 220,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.river.withValues(alpha: 0.08) : scheme.surface,
          borderRadius: BorderRadius.circular(AppSpace.radius),
          border: Border.all(color: selected ? AppColors.river : scheme.outline, width: selected ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${route.minutes.round()}',
                  style: AppType.figure(32, color: selected ? AppColors.river : scheme.onSurface),
                ),
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('min', style: text.titleSmall),
                ),
                const Spacer(),
                Text(km(route.distanceM), style: AppType.code(13, color: scheme.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 4),
            Text('via ${route.via}', maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
            const Spacer(),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (best) const AppBadge('Fastest', AppColors.river, icon: Ic.lightning),
                if (route.avoided > 0) AppBadge('Avoids ${route.avoided} closed', AppColors.safe, icon: Ic.shield),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final RouteStep step;
  final bool last;
  const _StepRow({required this.step, required this.last});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 40,
            child: Column(
              children: [
                IconDisc(Ic.maneuver(step.maneuver), last ? AppColors.rescue : AppColors.ink, size: 34),
                if (!last) Expanded(child: Container(width: 2, color: scheme.outline)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(step.instruction, style: text.titleSmall),
                  if (step.distanceM >= 20)
                    Text(km(step.distanceM), style: AppType.code(12.5, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Search sheet for the start or destination (the server searches its own
/// copy of Dhaka's places, so no internet is needed).
class _PlaceSearchSheet extends ConsumerStatefulWidget {
  final String title;
  final LatLng? near;
  final bool offerMyLocation;
  const _PlaceSearchSheet({required this.title, this.near, this.offerMyLocation = false});
  @override
  ConsumerState<_PlaceSearchSheet> createState() => _PlaceSearchSheetState();
}

class _PlaceSearchSheetState extends ConsumerState<_PlaceSearchSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Place> _results = const [];
  bool _loading = false;

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () => _search(value));
  }

  Future<void> _search(String value) async {
    if (value.trim().isEmpty) {
      setState(() => _results = const []);
      return;
    }
    setState(() => _loading = true);
    try {
      final found = await ref
          .read(apiProvider)
          .searchPlaces(value, lat: widget.near?.latitude, lng: widget.near?.longitude);
      if (mounted) setState(() => _results = found);
    } catch (_) {
      if (mounted) setState(() => _results = const []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final meta = ref.watch(metaProvider).value;
    final quick = _query.text.isEmpty ? (meta?.areas ?? const <Area>[]) : const <Area>[];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(widget.title, style: text.headlineSmall),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _query,
                autofocus: true,
                onChanged: (v) {
                  setState(() {});
                  _changed(v);
                },
                decoration: InputDecoration(
                  hintText: 'Area, street, hospital, station',
                  prefixIcon: const Icon(Ic.search, size: 20),
                  suffixIcon: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  if (widget.offerMyLocation)
                    _ResultTile(
                      icon: Ic.locate,
                      title: 'My location',
                      subtitle: 'Use GPS',
                      onTap: () =>
                          Navigator.pop(context, const Place(name: 'My location', kind: '_me', lat: 0, lng: 0)),
                    ),
                  _ResultTile(
                    icon: Ic.pin,
                    title: 'Choose on the map',
                    subtitle: 'Tap a point on the map',
                    onTap: () => Navigator.pop(context, const Place(name: 'Map', kind: '_map', lat: 0, lng: 0)),
                  ),
                  if (_results.isNotEmpty)
                    const Padding(padding: EdgeInsets.fromLTRB(12, 12, 12, 4), child: Eyebrow('Results')),
                  for (final (i, place) in _results.indexed)
                    Enter(
                      index: i,
                      child: _ResultTile(
                        icon: Ic.place(place.kind),
                        title: place.name,
                        subtitle: [
                          label(place.kind.toUpperCase()),
                          if (place.localName != null) place.localName!,
                        ].join(' - '),
                        onTap: () => Navigator.pop(context, place),
                      ),
                    ),
                  if (_query.text.isNotEmpty && !_loading && _results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No match. Try another spelling, or choose the point on the map.',
                        style: text.bodySmall,
                      ),
                    ),
                  if (quick.isNotEmpty)
                    const Padding(padding: EdgeInsets.fromLTRB(12, 12, 12, 4), child: Eyebrow('Popular areas')),
                  for (final area in quick)
                    _ResultTile(
                      icon: Ic.place('area'),
                      title: area.name,
                      subtitle: 'Area',
                      onTap: () =>
                          Navigator.pop(context, Place(name: area.name, kind: 'area', lat: area.lat, lng: area.lng)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _ResultTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.radiusSm)),
      leading: IconDisc(icon, Theme.of(context).colorScheme.onSurface, size: 38),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    );
  }
}
