import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../models/models.dart';

/// Feed filter: which tab and search text.
class FeedFilter {
  final String tab; // OPEN, SUBMITTED, DUPLICATES, DISPATCHED
  final String query;
  const FeedFilter({this.tab = 'OPEN', this.query = ''});
  FeedFilter copyWith({String? tab, String? query}) => FeedFilter(tab: tab ?? this.tab, query: query ?? this.query);
}

class FeedFilterNotifier extends Notifier<FeedFilter> {
  @override
  FeedFilter build() => const FeedFilter();
  void set(FeedFilter value) => state = value;
}

final feedFilterProvider = NotifierProvider<FeedFilterNotifier, FeedFilter>(FeedFilterNotifier.new);

final feedProvider = FutureProvider.autoDispose<List<Report>>((ref) {
  final f = ref.watch(feedFilterProvider);
  final api = ref.watch(apiProvider);
  return switch (f.tab) {
    'SUBMITTED' => api.feed(status: 'SUBMITTED', q: f.query),
    'DISPATCHED' => api.feed(status: 'DISPATCHED', q: f.query),
    'DUPLICATES' => api.feed(duplicatesOnly: true, q: f.query),
    _ => api.feed(q: f.query),
  };
});

final openIncidentsProvider = FutureProvider.autoDispose<List<Incident>>((ref) => ref.watch(apiProvider).incidents());
final unitsProvider = FutureProvider.autoDispose<List<Unit>>((ref) => ref.watch(apiProvider).units());
final kpisProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) async => Map<String, dynamic>.from((await ref.watch(apiProvider).summary())['kpis'] as Map),
);
final summaryProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(apiProvider).summary());
final incidentDetailProvider = FutureProvider.autoDispose.family<Incident, String>(
  (ref, id) => ref.watch(apiProvider).incident(id),
);
final nearestUnitsProvider = FutureProvider.autoDispose.family<List<(Unit, double)>, String>(
  (ref, id) => ref.watch(apiProvider).nearestUnits(id),
);

/// What the dispatcher has selected: a report (and its incident, if any).
class Selection {
  final String? reportId, incidentId;
  const Selection({this.reportId, this.incidentId});
  bool get isEmpty => reportId == null && incidentId == null;
}

class SelectionNotifier extends Notifier<Selection> {
  @override
  Selection build() => const Selection();
  void select(Selection value) => state = value;
  void clear() => state = const Selection();
}

final selectionProvider = NotifierProvider<SelectionNotifier, Selection>(SelectionNotifier.new);
