"""Small dictionaries sent with live events.

They carry only what a screen needs to update itself, never passwords or
reporter contact details.
"""

from core.models import Incident, Report, ResponseUnit, RoadSegment


def report_event(report: Report) -> dict:
    return {"id": report.id, "category": report.category, "status": report.status,
            "priority": report.priority, "priority_score": report.priority_score,
            "lat": report.lat, "lng": report.lng, "area": report.area,
            "incident_id": report.incident_id, "reporter_id": report.reporter_id,
            "duplicate_of_hint": report.duplicate_of_hint}


def incident_event(incident: Incident) -> dict:
    return {"id": incident.id, "category": incident.category, "status": incident.status,
            "priority": incident.priority, "lat": incident.centroid_lat, "lng": incident.centroid_lng,
            "report_ids": list(incident.report_ids), "assigned_unit_id": incident.assigned_unit_id,
            "road_segment_ids": list(incident.road_segment_ids)}


def unit_event(unit: ResponseUnit) -> dict:
    return {"id": unit.id, "unit_code": unit.unit_code, "unit_type": unit.unit_type,
            "status": unit.status, "on_duty": unit.on_duty, "lat": unit.lat, "lng": unit.lng,
            "user_id": unit.user_id, "current_incident_id": unit.current_incident_id}


def segment_event(segment: RoadSegment) -> dict:
    return {"id": segment.id, "name": segment.name, "status": segment.effective_status,
            "polyline": segment.polyline, "edge_ids": segment.edge_ids,
            "linked_incident_id": segment.linked_incident_id}
