import 'package:dio/dio.dart';

import '../models/models.dart';

/// Error shown to the user: the server's own message, or a network problem.
class ApiException implements Exception {
  final String code;
  final String message;
  final int? status;
  const ApiException(this.code, this.message, [this.status]);

  @override
  String toString() => message;
}

/// Typed wrapper around the UddharNow REST API (/api/v1).
class ApiClient {
  final String baseUrl;
  final String? token;
  final Dio _dio;

  ApiClient(this.baseUrl, this.token)
    : _dio = Dio(
        BaseOptions(
          baseUrl: '$baseUrl/api/v1',
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 20),
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );

  String mediaUrl(String? path) => path == null ? '' : '$baseUrl$path';
  String get tileUrl => '$baseUrl/tiles/{z}/{x}/{y}.png';
  String csvUrl(String table) => '$baseUrl/api/v1/analytics/export/$table.csv';

  Future<dynamic> _send(Future<Response<dynamic>> Function() call) async {
    try {
      return (await call()).data;
    } on DioException catch (e) {
      final data = e.response?.data;
      if (data is Map && data['error'] is Map) {
        final error = data['error'] as Map;
        throw ApiException(error['code'] ?? 'ERROR', error['message'] ?? 'Request failed', e.response?.statusCode);
      }
      if (e.response == null) {
        throw ApiException('NETWORK', 'Cannot reach the server at $baseUrl. Check Settings and your network.');
      }
      throw ApiException(
        'HTTP_${e.response?.statusCode}',
        'Server error (${e.response?.statusCode})',
        e.response?.statusCode,
      );
    }
  }

  Future<dynamic> get(String path, [Map<String, dynamic>? query]) =>
      _send(() => _dio.get(path, queryParameters: _clean(query)));
  Future<dynamic> post(String path, [Object? body]) => _send(() => _dio.post(path, data: body));
  Future<dynamic> put(String path, Object body) => _send(() => _dio.put(path, data: body));
  Future<dynamic> delete(String path) => _send(() => _dio.delete(path));

  static Map<String, dynamic>? _clean(Map<String, dynamic>? query) => query == null
      ? null
      : {
          for (final e in query.entries)
            if (e.value != null && e.value != '') e.key: e.value,
        };

  // accounts
  Future<(String, User)> login(String contact, String password) async {
    final j = await post('/auth/login', {'contact': contact, 'password': password});
    return (j['token'] as String, User.fromJson(j['user']));
  }

  Future<(String, User)> register(String name, String contact, String password) async {
    final j = await post('/auth/register', {'name': name, 'contact': contact, 'password': password});
    return (j['token'] as String, User.fromJson(j['user']));
  }

  Future<User> me() async => User.fromJson(await get('/auth/me'));
  Future<void> logout() async => post('/auth/logout');
  Future<Meta> meta() async => Meta.fromJson(await get('/meta'));
  Future<Map<String, dynamic>> health() async => Map<String, dynamic>.from(await get('/health'));

  // reports
  Future<Report> submitReport({
    required String category,
    required String urgency,
    required String roadImpact,
    required String description,
    required double lat,
    required double lng,
    String area = '',
    String? deviceId,
    List<int>? photoBytes,
    String? photoName,
  }) async {
    final form = FormData.fromMap({
      'category': category,
      'urgency': urgency,
      'road_impact': roadImpact,
      'description': description,
      'lat': lat.toString(),
      'lng': lng.toString(),
      'area': area,
      'device_id': ?deviceId,
      if (photoBytes != null) 'photo': MultipartFile.fromBytes(photoBytes, filename: photoName ?? 'photo.jpg'),
    });
    return Report.fromJson(await post('/reports', form));
  }

  Future<Report> followup(String reportId, String note, {List<int>? photoBytes, String? photoName}) async {
    final form = FormData.fromMap({
      'note': note,
      if (photoBytes != null) 'photo': MultipartFile.fromBytes(photoBytes, filename: photoName ?? 'photo.jpg'),
    });
    return Report.fromJson(await post('/reports/$reportId/followup', form));
  }

  Future<List<Report>> myReports({String? status, String? q}) async => [
    for (final r in await get('/reports/mine', {'status': status, 'q': q})) Report.fromJson(r),
  ];
  Future<Report> report(String id) async => Report.fromJson(await get('/reports/$id'));

  Future<List<(Incident, double)>> nearby(double lat, double lng, {double radiusKm = 5, String? category}) async => [
    for (final row in await get('/alerts/nearby', {
      'lat': lat,
      'lng': lng,
      'radius_km': radiusKm,
      'category': category,
    }))
      (Incident.fromJson(row['incident']), (row['distance_m'] as num).toDouble()),
  ];

  // dispatcher
  Future<List<Report>> feed({String? status, String? category, String? q, bool duplicatesOnly = false}) async => [
    for (final r in await get('/feed', {
      'status': status,
      'category': category,
      'q': q,
      if (duplicatesOnly) 'duplicates_only': true,
    }))
      Report.fromJson(r),
  ];
  Future<List<Incident>> incidents({String? status}) async => [
    for (final i in await get('/incidents', {'status': status})) Incident.fromJson(i),
  ];
  Future<Incident> incident(String id) async => Incident.fromJson(await get('/incidents/$id'));
  Future<Incident> verify(String reportId) async => Incident.fromJson(await post('/reports/$reportId/verify'));
  Future<void> reject(String reportId, String reason) async => post('/reports/$reportId/reject', {'reason': reason});
  Future<Incident> merge(String reportId, String incidentId) async =>
      Incident.fromJson(await post('/reports/$reportId/merge', {'incident_id': incidentId}));
  Future<void> setPriority(String incidentId, String priority) async =>
      post('/incidents/$incidentId/priority', {'priority': priority});
  Future<List<(Unit, double)>> nearestUnits(String incidentId) async => [
    for (final row in await get('/incidents/$incidentId/nearest-units'))
      (Unit.fromJson(row['unit']), (row['distance_m'] as num).toDouble()),
  ];
  Future<void> assign(String incidentId, String unitId) async =>
      post('/incidents/$incidentId/assign', {'unit_id': unitId});
  Future<void> recall(String incidentId) async => post('/incidents/$incidentId/recall');
  Future<void> resolve(String incidentId) async => post('/incidents/$incidentId/resolve');
  Future<Map<String, dynamic>> summary() async => Map<String, dynamic>.from(await get('/analytics/summary'));

  // units
  Future<List<Unit>> units({String? type, String? status}) async => [
    for (final u in await get('/units', {'unit_type': type, 'status': status})) Unit.fromJson(u),
  ];
  Future<Unit> addUnit(Map<String, dynamic> body) async => Unit.fromJson(await post('/units', body));
  Future<Unit> updateUnit(String id, Map<String, dynamic> body) async => Unit.fromJson(await put('/units/$id', body));
  Future<void> deleteUnit(String id) async => delete('/units/$id');

  Future<(Unit, Incident?, List<Report>)> myMission() async {
    final j = await get('/units/me/mission');
    return (
      Unit.fromJson(j['unit']),
      j['incident'] == null ? null : Incident.fromJson(j['incident']),
      [for (final r in j['reports'] as List) Report.fromJson(r)],
    );
  }

  Future<void> setDuty(bool onDuty) async => post('/units/me/duty', {'on_duty': onDuty});
  Future<void> arrived() async => post('/units/me/arrived');
  Future<void> completeMission() async => post('/units/me/complete');
  Future<void> moveUnit(double lat, double lng) async => post('/units/me/location', {'lat': lat, 'lng': lng});

  // roads and routes
  Future<List<RoadSegment>> roads({String? status}) async => [
    for (final s in await get('/roads/list', {'status': status})) RoadSegment.fromJson(s),
  ];
  Future<List<(RoadSegment, double)>> roadsNear(double lat, double lng) async => [
    for (final row in await get('/roads/near', {'lat': lat, 'lng': lng}))
      (RoadSegment.fromJson(row['segment']), (row['distance_m'] as num).toDouble()),
  ];
  Future<void> vote(String segmentId, String vote) async => post('/roads/$segmentId/vote', {'vote': vote});
  Future<void> overrideRoad(String segmentId, String status) async =>
      post('/roads/$segmentId/override', {'status': status});
  Future<void> clearOverride(String segmentId) async => post('/roads/$segmentId/clear-override');
  Future<void> reopenRoad(String segmentId) async => post('/roads/$segmentId/reopen');

  Future<RouteResult> safeRoute(
    double fromLat,
    double fromLng,
    double toLat,
    double toLng,
    String mode, {
    int alternatives = 2,
  }) async => RouteResult.fromJson(
    await post('/routes/safe', {
      'from_lat': fromLat,
      'from_lng': fromLng,
      'to_lat': toLat,
      'to_lng': toLng,
      'mode': mode,
      'alternatives': alternatives,
    }),
  );

  // places
  Future<List<Place>> searchPlaces(String query, {double? lat, double? lng}) async => [
    for (final p in await get('/places/search', {'q': query, 'lat': lat, 'lng': lng, 'limit': 8})) Place.fromJson(p),
  ];
  Future<String> placeName(double lat, double lng) async =>
      (await get('/places/reverse', {'lat': lat, 'lng': lng}))['label'] as String;
  Future<List<Place>> services(double lat, double lng, {double radiusKm = 4}) async => [
    for (final p in await get('/places/services', {'lat': lat, 'lng': lng, 'radius_km': radiusKm})) Place.fromJson(p),
  ];
}
