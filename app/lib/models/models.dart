/// Plain data classes mirroring the API JSON. Business rules live on the
/// server; these only read what the API sends.
library;

DateTime? _date(Object? value) => value == null ? null : DateTime.tryParse(value as String)?.toLocal();
double _num(Object? value) => (value as num?)?.toDouble() ?? 0;
List<String> _strings(Object? value) => [for (final v in (value as List? ?? const [])) v.toString()];

class User {
  final String id, name, contact, role, language;
  const User({required this.id, required this.name, required this.contact, required this.role, this.language = 'en'});

  factory User.fromJson(Map<String, dynamic> j) =>
      User(id: j['id'], name: j['name'], contact: j['contact'], role: j['role'], language: j['language'] ?? 'en');

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'contact': contact, 'role': role, 'language': language};

  bool get isDispatcher => role == 'DISPATCHER';
  bool get isResponder => role == 'RESPONDER';
}

class HistoryStep {
  final DateTime? at;
  final String actor, action, note;
  final String? photoUrl;
  const HistoryStep({this.at, required this.actor, required this.action, required this.note, this.photoUrl});

  factory HistoryStep.fromJson(Map<String, dynamic> j) => HistoryStep(
    at: _date(j['at']),
    actor: j['actor'] ?? '',
    action: j['action'] ?? '',
    note: j['note'] ?? '',
    photoUrl: j['photo_url'],
  );
}

class Report {
  final String id, category, urgency, roadImpact, description, status, area;
  final double lat, lng;
  final String? reporterId, priority, incidentId, duplicateOf, photoUrl;
  final double? priorityScore;
  final DateTime? createdAt;
  final List<HistoryStep> history;
  final Map<String, dynamic>? reporter;

  const Report({
    required this.id,
    required this.category,
    required this.urgency,
    required this.roadImpact,
    required this.description,
    required this.status,
    required this.area,
    required this.lat,
    required this.lng,
    this.reporterId,
    this.priority,
    this.incidentId,
    this.duplicateOf,
    this.photoUrl,
    this.priorityScore,
    this.createdAt,
    this.history = const [],
    this.reporter,
  });

  factory Report.fromJson(Map<String, dynamic> j) => Report(
    id: j['id'],
    category: j['category'],
    urgency: j['reported_urgency'],
    roadImpact: j['road_impact'],
    description: j['description'],
    status: j['status'],
    area: j['area'] ?? '',
    lat: _num(j['lat']),
    lng: _num(j['lng']),
    reporterId: j['reporter_id'],
    priority: j['priority'],
    incidentId: j['incident_id'],
    duplicateOf: j['duplicate_of_hint'],
    photoUrl: j['photo_url'],
    priorityScore: (j['priority_score'] as num?)?.toDouble(),
    createdAt: _date(j['created_at']),
    history: [for (final h in (j['history'] as List? ?? const [])) HistoryStep.fromJson(h)],
    reporter: j['reporter'],
  );

  bool get isOpen => const {'SUBMITTED', 'VERIFIED', 'DISPATCHED'}.contains(status);
}

class Incident {
  final String id, category, priority, status;
  final double lat, lng;
  final List<String> reportIds, roadSegmentIds;
  final String? assignedUnitId;
  final DateTime? createdAt;
  final List<Report> reports;

  const Incident({
    required this.id,
    required this.category,
    required this.priority,
    required this.status,
    required this.lat,
    required this.lng,
    this.reportIds = const [],
    this.roadSegmentIds = const [],
    this.assignedUnitId,
    this.createdAt,
    this.reports = const [],
  });

  /// Accepts both the REST shape (centroid_lat) and the live-event shape (lat).
  factory Incident.fromJson(Map<String, dynamic> j) => Incident(
    id: j['id'],
    category: j['category'],
    priority: j['priority'],
    status: j['status'],
    lat: _num(j['centroid_lat'] ?? j['lat']),
    lng: _num(j['centroid_lng'] ?? j['lng']),
    reportIds: _strings(j['report_ids']),
    roadSegmentIds: _strings(j['road_segment_ids']),
    assignedUnitId: j['assigned_unit_id'],
    createdAt: _date(j['created_at']),
    reports: [for (final r in (j['reports'] as List? ?? const [])) Report.fromJson(r)],
  );

  int get reportCount => reportIds.length;
}

class Unit {
  final String id, code, type, status, zone;
  final double lat, lng;
  final bool onDuty;
  final String? userId, currentIncidentId, contact;

  const Unit({
    required this.id,
    required this.code,
    required this.type,
    required this.status,
    required this.zone,
    required this.lat,
    required this.lng,
    required this.onDuty,
    this.userId,
    this.currentIncidentId,
    this.contact,
  });

  factory Unit.fromJson(Map<String, dynamic> j) => Unit(
    id: j['id'],
    code: j['unit_code'],
    type: j['unit_type'],
    status: j['status'],
    zone: j['zone'] ?? '',
    lat: _num(j['lat']),
    lng: _num(j['lng']),
    onDuty: j['on_duty'] == true,
    userId: j['user_id'],
    currentIncidentId: j['current_incident_id'],
    contact: j['contact'],
  );
}

class RoadSegment {
  final String id, name, status;
  final List<List<double>> polyline;
  final String? linkedIncidentId, override;

  const RoadSegment({
    required this.id,
    required this.name,
    required this.status,
    required this.polyline,
    this.linkedIncidentId,
    this.override,
  });

  factory RoadSegment.fromJson(Map<String, dynamic> j) => RoadSegment(
    id: j['id'],
    name: j['name'],
    status: j['effective_status'] ?? j['status'],
    polyline: [
      for (final p in j['polyline'] as List) [_num(p[0]), _num(p[1])],
    ],
    linkedIncidentId: j['linked_incident_id'],
    override: j['override_status'],
  );
}

class RouteStep {
  final String maneuver, instruction, road;
  final double distanceM, lat, lng;
  const RouteStep({
    required this.maneuver,
    required this.instruction,
    required this.road,
    required this.distanceM,
    required this.lat,
    required this.lng,
  });

  factory RouteStep.fromJson(Map<String, dynamic> j) => RouteStep(
    maneuver: j['maneuver'],
    instruction: j['instruction'],
    road: j['road'] ?? '',
    distanceM: _num(j['distance_m']),
    lat: _num(j['lat']),
    lng: _num(j['lng']),
  );
}

class RouteResult {
  final String mode;
  final double distanceM, minutes, extraM, trafficFactor;
  final int avoided;
  final List<List<double>> polyline;
  final List<String> streetNames;
  final List<RouteStep> steps;
  final List<RouteResult> alternatives;

  const RouteResult({
    required this.mode,
    required this.distanceM,
    required this.minutes,
    required this.extraM,
    required this.avoided,
    required this.polyline,
    required this.streetNames,
    this.steps = const [],
    this.alternatives = const [],
    this.trafficFactor = 1,
  });

  factory RouteResult.fromJson(Map<String, dynamic> j) => RouteResult(
    mode: j['mode'],
    distanceM: _num(j['distance_m']),
    minutes: _num(j['minutes']),
    extraM: _num(j['extra_m']),
    avoided: (j['avoided'] as num).toInt(),
    polyline: [
      for (final p in j['polyline'] as List) [_num(p[0]), _num(p[1])],
    ],
    streetNames: _strings(j['street_names']),
    steps: [for (final s in (j['steps'] as List? ?? const [])) RouteStep.fromJson(s)],
    alternatives: [for (final a in (j['alternatives'] as List? ?? const [])) RouteResult.fromJson(a)],
    trafficFactor: (j['traffic_factor'] as num?)?.toDouble() ?? 1,
  );

  /// Road the route spends longest on, shown as "via ...".
  String get via {
    final named = steps.where((s) => s.road.isNotEmpty && s.road != 'unnamed road' && s.maneuver != 'arrive').toList();
    if (named.isEmpty) return streetNames.isEmpty ? 'local roads' : streetNames.first;
    named.sort((a, b) => b.distanceM.compareTo(a.distanceM));
    return named.first.road;
  }
}

/// A searchable place: area, street, hospital, fire station ...
class Place {
  final String name, kind;
  final String? localName;
  final double lat, lng;
  final double? distanceM;
  const Place({
    required this.name,
    required this.kind,
    required this.lat,
    required this.lng,
    this.localName,
    this.distanceM,
  });

  factory Place.fromJson(Map<String, dynamic> j) => Place(
    name: j['name'],
    kind: j['kind'],
    lat: _num(j['lat']),
    lng: _num(j['lng']),
    localName: j['local_name'],
    distanceM: (j['distance_m'] as num?)?.toDouble(),
  );
}

class Area {
  final String name;
  final double lat, lng;
  const Area(this.name, this.lat, this.lng);
}

/// Fixed choices from GET /meta, so forms always match the server.
class Meta {
  final List<String> categories,
      urgencyLevels,
      roadImpacts,
      reportStatuses,
      unitTypes,
      unitStatuses,
      roadStatuses,
      travelModes;
  final List<Area> areas;
  final int descriptionMin, descriptionMax;

  const Meta({
    required this.categories,
    required this.urgencyLevels,
    required this.roadImpacts,
    required this.reportStatuses,
    required this.unitTypes,
    required this.unitStatuses,
    required this.roadStatuses,
    required this.travelModes,
    required this.areas,
    required this.descriptionMin,
    required this.descriptionMax,
  });

  factory Meta.fromJson(Map<String, dynamic> j) => Meta(
    categories: _strings(j['categories']),
    urgencyLevels: _strings(j['urgency_levels']),
    roadImpacts: _strings(j['road_impacts']),
    reportStatuses: _strings(j['report_statuses']),
    unitTypes: _strings(j['unit_types']),
    unitStatuses: _strings(j['unit_statuses']),
    roadStatuses: _strings(j['road_statuses']),
    travelModes: _strings(j['travel_modes']),
    areas: [for (final a in j['areas'] as List) Area(a['name'], _num(a['lat']), _num(a['lng']))],
    descriptionMin: j['limits']['description_min'],
    descriptionMax: j['limits']['description_max'],
  );
}

/// One message from the live feed.
class LiveEvent {
  final String type;
  final Map<String, dynamic> data;
  const LiveEvent(this.type, this.data);
}
