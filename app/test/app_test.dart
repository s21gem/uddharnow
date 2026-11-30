import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uddharnow/core/labels.dart';
import 'package:uddharnow/core/providers.dart';
import 'package:uddharnow/core/theme.dart';
import 'package:uddharnow/features/auth/auth_screens.dart';
import 'package:uddharnow/models/models.dart';
import 'package:uddharnow/widgets/common.dart';

void main() {
  group('models', () {
    test('Report reads the API shape', () {
      final r = Report.fromJson({
        'id': 'REP-0001', 'category': 'FIRE', 'reported_urgency': 'HIGH', 'road_impact': 'BLOCKED',
        'description': 'Smoke from a building', 'status': 'VERIFIED', 'area': 'Karwan Bazar',
        'lat': 23.75, 'lng': 90.39, 'priority': 'CRITICAL', 'priority_score': 82.5,
        'created_at': '2026-11-18T09:00:00+00:00',
        'history': [
          {'at': '2026-11-18T09:00:00+00:00', 'actor': 'guest', 'action': 'SUBMITTED', 'note': ''},
        ],
      });
      expect(r.isOpen, isTrue);
      expect(r.priorityScore, 82.5);
      expect(r.history.single.action, 'SUBMITTED');
    });

    test('Incident accepts REST and live-event shapes', () {
      final rest = Incident.fromJson({'id': 'INC-1', 'category': 'FLOOD', 'priority': 'HIGH', 'status': 'VERIFIED',
          'centroid_lat': 23.7, 'centroid_lng': 90.4, 'report_ids': ['REP-1', 'REP-2']});
      final live = Incident.fromJson({'id': 'INC-1', 'category': 'FLOOD', 'priority': 'HIGH', 'status': 'VERIFIED',
          'lat': 23.7, 'lng': 90.4, 'report_ids': ['REP-1']});
      expect(rest.reportCount, 2);
      expect(live.lat, rest.lat);
    });
  });

  group('labels and colours', () {
    test('codes become readable labels', () {
      expect(label('RICKSHAW_BIKE'), 'Rickshaw / bike');
      expect(label('ROADBLOCK'), 'Roadblock');
      expect(label('EN_ROUTE'), 'En route');
      expect(km(850), '850 m');
      expect(km(2450), '2.5 km');
    });

    test('status colours follow the PRD tokens', () {
      expect(AppColors.priority('CRITICAL'), AppColors.critical);
      expect(AppColors.road('PARTIAL'), AppColors.medium);
      expect(AppColors.road('CLEAR'), AppColors.clear);
    });
  });

  testWidgets('priority badge shows a text label, not colour alone', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PriorityBadge('CRITICAL'))));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Critical'), findsOneWidget);
  });

  testWidgets('login screen offers guest emergency report', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      child: const MaterialApp(home: LoginScreen()),
    ));
    await tester.pump(const Duration(seconds: 2)); // let the entrance animations finish
    expect(find.text('Report emergency'), findsOneWidget);
    expect(find.text('New here? Create a citizen account'), findsOneWidget);
    expect(find.text('DEMO ACCOUNTS - TAP TO LOG IN'), findsOneWidget);
    expect(find.text('Dispatcher'), findsOneWidget);
  });

  test('server address is cleaned before saving', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    await container.read(serverUrlProvider.notifier).set(' 192.168.0.105:8000/ ');
    expect(container.read(serverUrlProvider), 'http://192.168.0.105:8000');
  });
}
