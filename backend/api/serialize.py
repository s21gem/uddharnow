"""Model objects -> JSON-ready dicts for responses."""

from core.models import Incident, Report, ResponseUnit, RoadSegment, User

MEDIA_PREFIX = "/media/"


def photo_url(path: str | None) -> str | None:
    """Stored as 'uploads/abc.jpg'; served at '/media/abc.jpg'."""
    if not path:
        return None
    return MEDIA_PREFIX + path.split("/")[-1]


def report_out(report: Report, include_contact_of: User | None = None) -> dict:
    data = report.to_dict()
    data["photo_url"] = photo_url(report.photo_path)
    for step in data["history"]:
        if "photo" in step:
            step["photo_url"] = photo_url(step["photo"])
    data.pop("device_id", None)
    if include_contact_of is not None:
        data["reporter"] = {"name": include_contact_of.name, "contact": include_contact_of.contact}
    return data


def incident_out(incident: Incident) -> dict:
    data = incident.to_dict()
    data["report_count"] = incident.report_count
    return data


def unit_out(unit: ResponseUnit) -> dict:
    return unit.to_dict()


def segment_out(segment: RoadSegment) -> dict:
    data = segment.to_dict()
    data["effective_status"] = segment.effective_status
    return data


def segments_geojson(segments: list[RoadSegment]) -> dict:
    """GeoJSON FeatureCollection; GeoJSON wants [lng, lat] order."""
    return {
        "type": "FeatureCollection",
        "features": [
            {
                "type": "Feature",
                "id": s.id,
                "geometry": {"type": "LineString", "coordinates": [[p[1], p[0]] for p in s.polyline]},
                "properties": {"name": s.name, "status": s.effective_status,
                               "override": s.override_status, "linked_incident_id": s.linked_incident_id,
                               "updated_at": s.updated_at},
            }
            for s in segments
        ],
    }
