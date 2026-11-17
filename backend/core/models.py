"""Entity classes for UddharNow.

Every entity extends ``Entity``, which gives it an ID, a creation time and
``to_dict`` / ``from_dict`` for storage. Each subclass lists its stored
attributes in ``FIELDS`` and keeps its own rules (status changes, locking,
assignment) in methods, so the rules travel with the data.
"""

import copy
from datetime import datetime, timedelta, timezone

from core import security
from core.constants import (
    CATEGORIES,
    DESCRIPTION_MAX,
    DESCRIPTION_MIN,
    LANGUAGES,
    LOCK_MINUTES,
    MAX_FAILED_LOGINS,
    OPEN_STATUSES,
    PRIORITY_BANDS,
    REPORT_STATUSES,
    ROAD_IMPACTS,
    ROAD_STATUSES,
    ROLES,
    TRANSITIONS,
    UNIT_STATUSES,
    UNIT_TRANSITIONS,
    UNIT_TYPES,
    URGENCY_LEVELS,
)
from core.exceptions import InvalidTransitionError, ValidationError
from core.geo import grid_cell
from core.validators import (
    clean_text,
    parse_float,
    validate_choice,
    validate_contact,
    validate_coords,
    validate_name,
    validate_password,
)


# ---------------------------------------------------------------------------
# Time helpers (all times are stored as ISO 8601 text in UTC)
# ---------------------------------------------------------------------------
def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def to_iso(moment: datetime) -> str:
    return moment.astimezone(timezone.utc).isoformat(timespec="seconds")


def parse_iso(text: str) -> datetime:
    moment = datetime.fromisoformat(text)
    return moment if moment.tzinfo else moment.replace(tzinfo=timezone.utc)


def priority_band(score: float) -> str:
    """Map a 0-100 priority score to LOW, MEDIUM, HIGH or CRITICAL."""
    for lowest, priority in PRIORITY_BANDS:
        if score >= lowest:
            return priority
    return "LOW"


# ---------------------------------------------------------------------------
# Base class
# ---------------------------------------------------------------------------
class Entity:
    """Shared behaviour: identity, creation time, conversion to and from dict."""

    PREFIX = "ENT"                 # ID prefix, e.g. REP for REP-0001
    FIELDS: tuple[str, ...] = ()   # attributes saved to storage, in order

    def __init__(self, id: str = "", created_at: str | None = None):
        self.id = id
        self.created_at = created_at or to_iso(utc_now())

    def to_dict(self) -> dict:
        """Copy of every stored attribute (lists and dicts are copied too)."""
        return {name: copy.deepcopy(getattr(self, name)) for name in self.FIELDS}

    @classmethod
    def from_dict(cls, data: dict):
        """Rebuild an object from a stored dict; unknown keys are ignored."""
        if not isinstance(data, dict):
            raise ValidationError(cls.__name__, "record must be a JSON object")
        known = {key: value for key, value in data.items() if key in cls.FIELDS}
        try:
            return cls(**known)
        except TypeError as exc:   # a required attribute is missing
            raise ValidationError(cls.__name__, f"incomplete record ({exc})") from None

    def __eq__(self, other) -> bool:
        return type(self) is type(other) and self.to_dict() == other.to_dict()

    def __repr__(self) -> str:
        return f"{type(self).__name__}({self.id!r})"


# ---------------------------------------------------------------------------
# User
# ---------------------------------------------------------------------------
class User(Entity):
    PREFIX = "USR"
    FIELDS = ("id", "name", "contact", "role", "password_hash", "salt", "language",
              "failed_logins", "locked_until", "created_at")

    def __init__(self, name: str, contact: str, role: str, password_hash: str = "",
                 salt: str = "", language: str = "en", failed_logins: int = 0,
                 locked_until: str | None = None, id: str = "", created_at: str | None = None):
        super().__init__(id, created_at)
        self.name = validate_name(name)
        self.contact = validate_contact(contact)
        self.role = validate_choice(role, ROLES, "role")
        self.password_hash = password_hash
        self.salt = salt
        self.language = validate_choice(language, LANGUAGES, "language").lower()
        self.failed_logins = int(failed_logins)
        self.locked_until = locked_until

    def set_password(self, password: str) -> None:
        validate_password(password)
        self.salt, self.password_hash = security.hash_password(password)

    def check_password(self, password: str) -> bool:
        return security.verify_password(password, self.salt, self.password_hash)

    def is_locked(self, now: datetime | None = None) -> bool:
        if not self.locked_until:
            return False
        return (now or utc_now()) < parse_iso(self.locked_until)

    def record_failed_login(self, now: datetime | None = None) -> None:
        """Count a wrong password; lock the account after too many in a row."""
        self.failed_logins += 1
        if self.failed_logins >= MAX_FAILED_LOGINS:
            self.locked_until = to_iso((now or utc_now()) + timedelta(minutes=LOCK_MINUTES))
            self.failed_logins = 0

    def reset_failed_logins(self) -> None:
        self.failed_logins = 0
        self.locked_until = None

    def public_dict(self) -> dict:
        """User data that is safe to send to a client (no hash or salt)."""
        data = self.to_dict()
        for secret in ("password_hash", "salt", "failed_logins", "locked_until"):
            data.pop(secret)
        return data

    def __str__(self) -> str:
        return f"{self.id} {self.name} ({self.role})"


# ---------------------------------------------------------------------------
# Report: one citizen's submission
# ---------------------------------------------------------------------------
class Report(Entity):
    PREFIX = "REP"
    FIELDS = ("id", "reporter_id", "device_id", "category", "reported_urgency", "road_impact",
              "description", "lat", "lng", "area", "photo_path", "status", "priority_score",
              "priority", "incident_id", "duplicate_of_hint", "history", "created_at",
              # Final-term fields, empty until the models arrive
              "predicted_severity", "triage_confidence", "reason_tags", "inference_ms")

    def __init__(self, category: str, reported_urgency: str, description: str, lat, lng,
                 road_impact: str = "NONE", reporter_id: str | None = None,
                 device_id: str | None = None, area: str = "", photo_path: str | None = None,
                 status: str = "SUBMITTED", priority_score: float | None = None,
                 priority: str | None = None, incident_id: str | None = None,
                 duplicate_of_hint: str | None = None, history: list | None = None,
                 id: str = "", created_at: str | None = None,
                 predicted_severity: str | None = None, triage_confidence: float | None = None,
                 reason_tags: list | None = None, inference_ms: float | None = None):
        super().__init__(id, created_at)
        self.reporter_id = reporter_id
        self.device_id = device_id
        self.category = validate_choice(category, CATEGORIES, "category")
        self.reported_urgency = validate_choice(reported_urgency, URGENCY_LEVELS, "urgency")
        self.road_impact = validate_choice(road_impact, ROAD_IMPACTS, "road_impact")
        self.description = clean_text(description, "description", DESCRIPTION_MIN, DESCRIPTION_MAX)
        self.lat, self.lng = validate_coords(lat, lng)
        self.area = (area or "").strip()
        self.photo_path = photo_path
        self.status = validate_choice(status, REPORT_STATUSES, "status")
        self.priority_score = priority_score
        self.priority = priority
        self.incident_id = incident_id
        self.duplicate_of_hint = duplicate_of_hint
        self.history = history if history is not None else [
            {"at": self.created_at, "actor": reporter_id or "guest", "action": "SUBMITTED", "note": ""}
        ]
        self.predicted_severity = predicted_severity
        self.triage_confidence = triage_confidence
        self.reason_tags = reason_tags if reason_tags is not None else []
        self.inference_ms = inference_ms

    # -- derived values ---------------------------------------------------
    @property
    def location(self) -> tuple[float, float]:
        return (self.lat, self.lng)

    @property
    def grid_cell(self) -> str:
        return grid_cell(self.lat, self.lng)

    @property
    def is_open(self) -> bool:
        return self.status in OPEN_STATUSES

    # -- behaviour ---------------------------------------------------------
    def add_history(self, action: str, actor: str, note: str = "", now: datetime | None = None) -> None:
        self.history.append({"at": to_iso(now or utc_now()), "actor": actor, "action": action, "note": note})

    def change_status(self, new_status: str, actor: str, note: str = "", now: datetime | None = None) -> None:
        """Move to a new status if the rules in TRANSITIONS allow it."""
        new_status = validate_choice(new_status, REPORT_STATUSES, "status")
        if new_status not in TRANSITIONS[self.status]:
            raise InvalidTransitionError(f"Report {self.id} cannot go from {self.status} to {new_status}")
        self.status = new_status
        self.add_history(new_status, actor, note, now)

    def set_priority(self, score: float, actor: str, now: datetime | None = None) -> None:
        """Store a 0-100 score and its band; the change is kept in the history."""
        score = min(100.0, max(0.0, parse_float(score, "priority_score")))
        self.priority_score = round(score, 1)
        self.priority = priority_band(score)
        self.add_history("PRIORITY", actor, f"{self.priority} ({self.priority_score})", now)

    def __str__(self) -> str:
        return f"{self.id} {self.category} {self.status} @ {self.area or self.location}"


# ---------------------------------------------------------------------------
# Incident: one real event, made of one or more reports
# ---------------------------------------------------------------------------
class Incident(Entity):
    PREFIX = "INC"
    FIELDS = ("id", "report_ids", "category", "priority", "status", "centroid_lat",
              "centroid_lng", "assigned_unit_id", "road_segment_ids", "verified_at",
              "dispatched_at", "resolved_at", "created_at",
              "cluster_confidence", "cluster_radius_m")

    _TIME_FIELD = {"VERIFIED": "verified_at", "DISPATCHED": "dispatched_at", "RESOLVED": "resolved_at"}

    def __init__(self, category: str, centroid_lat, centroid_lng, report_ids: list | None = None,
                 priority: str = "LOW", status: str = "SUBMITTED",
                 assigned_unit_id: str | None = None, road_segment_ids: list | None = None,
                 verified_at: str | None = None, dispatched_at: str | None = None,
                 resolved_at: str | None = None, id: str = "", created_at: str | None = None,
                 cluster_confidence: float | None = None, cluster_radius_m: float | None = None):
        super().__init__(id, created_at)
        self.category = validate_choice(category, CATEGORIES, "category")
        self.centroid_lat, self.centroid_lng = validate_coords(centroid_lat, centroid_lng)
        self.report_ids = list(report_ids or [])
        self.priority = validate_choice(priority, URGENCY_LEVELS, "priority")
        self.status = validate_choice(status, REPORT_STATUSES, "status")
        self.assigned_unit_id = assigned_unit_id
        self.road_segment_ids = list(road_segment_ids or [])
        self.verified_at = verified_at
        self.dispatched_at = dispatched_at
        self.resolved_at = resolved_at
        self.cluster_confidence = cluster_confidence
        self.cluster_radius_m = cluster_radius_m

    @property
    def report_count(self) -> int:
        return len(self.report_ids)

    @property
    def grid_cell(self) -> str:
        return grid_cell(self.centroid_lat, self.centroid_lng)

    @property
    def is_open(self) -> bool:
        return self.status in OPEN_STATUSES

    def add_report(self, report_id: str) -> None:
        if report_id not in self.report_ids:
            self.report_ids.append(report_id)

    def recompute_centroid(self, points: list[tuple[float, float]]) -> None:
        """Set the centre to the average position of the given (lat, lng) points."""
        if not points:
            raise ValidationError("points", "need at least one location")
        lat = sum(p[0] for p in points) / len(points)
        lng = sum(p[1] for p in points) / len(points)
        self.centroid_lat, self.centroid_lng = validate_coords(lat, lng)

    def change_status(self, new_status: str, now: datetime | None = None) -> None:
        new_status = validate_choice(new_status, REPORT_STATUSES, "status")
        if new_status not in TRANSITIONS[self.status]:
            raise InvalidTransitionError(f"Incident {self.id} cannot go from {self.status} to {new_status}")
        if self.status == "DISPATCHED" and new_status == "VERIFIED":   # recall
            self.assigned_unit_id = None
            self.dispatched_at = None
        self.status = new_status
        field = self._TIME_FIELD.get(new_status)
        if field:
            setattr(self, field, to_iso(now or utc_now()))

    def __str__(self) -> str:
        return f"{self.id} {self.category} {self.priority} {self.status} ({self.report_count} reports)"


# ---------------------------------------------------------------------------
# Response unit: fire engine, ambulance, rescue squad or volunteer team
# ---------------------------------------------------------------------------
class ResponseUnit(Entity):
    PREFIX = "UNT"
    FIELDS = ("id", "unit_code", "unit_type", "lat", "lng", "zone", "status", "on_duty",
              "user_id", "current_incident_id", "contact", "created_at",
              "capacity_score", "avg_speed_kmh")

    def __init__(self, unit_code: str, unit_type: str, lat, lng, zone: str = "",
                 status: str = "AVAILABLE", on_duty: bool = True, user_id: str | None = None,
                 current_incident_id: str | None = None, contact: str | None = None,
                 id: str = "", created_at: str | None = None,
                 capacity_score: int | None = None, avg_speed_kmh: float | None = None):
        super().__init__(id, created_at)
        self.unit_code = clean_text(unit_code, "unit_code", 3, 12).upper()
        self.unit_type = validate_choice(unit_type, UNIT_TYPES, "unit_type")
        self.lat, self.lng = validate_coords(lat, lng)
        self.zone = (zone or "").strip()
        self.status = validate_choice(status, UNIT_STATUSES, "status")
        self.on_duty = bool(on_duty)
        self.user_id = user_id
        self.current_incident_id = current_incident_id
        self.contact = validate_contact(contact) if contact else None
        self.capacity_score = capacity_score
        self.avg_speed_kmh = avg_speed_kmh

    @property
    def grid_cell(self) -> str:
        return grid_cell(self.lat, self.lng)

    @property
    def is_available(self) -> bool:
        return self.on_duty and self.status == "AVAILABLE"

    def _move(self, new_status: str) -> None:
        if new_status not in UNIT_TRANSITIONS[self.status]:
            raise InvalidTransitionError(f"Unit {self.unit_code} cannot go from {self.status} to {new_status}")
        self.status = new_status

    def assign(self, incident_id: str) -> None:
        if not self.is_available:
            raise InvalidTransitionError(f"Unit {self.unit_code} is not available ({self.status})")
        self._move("EN_ROUTE")
        self.current_incident_id = incident_id

    def arrive(self) -> None:
        self._move("ON_SCENE")

    def release(self) -> None:
        """Mission finished or recalled: back to AVAILABLE."""
        self._move("AVAILABLE")
        self.current_incident_id = None

    def set_duty(self, on_duty: bool) -> None:
        if on_duty == self.on_duty:
            return
        if not on_duty and self.current_incident_id:
            raise InvalidTransitionError(f"Unit {self.unit_code} is on a mission and cannot go off duty")
        self._move("AVAILABLE" if on_duty else "OFFLINE")
        self.on_duty = on_duty

    def move_to(self, lat, lng) -> None:
        self.lat, self.lng = validate_coords(lat, lng)

    def __str__(self) -> str:
        return f"{self.unit_code} {self.unit_type} {self.status}"


# ---------------------------------------------------------------------------
# Road segment: status overlay on a stretch of the road graph
# ---------------------------------------------------------------------------
class RoadSegment(Entity):
    PREFIX = "SEG"
    FIELDS = ("id", "name", "edge_ids", "polyline", "length_m", "status", "override_status",
              "override_by", "linked_incident_id", "updated_at", "created_at",
              "osm_way_id", "penalty")

    def __init__(self, name: str, polyline: list, edge_ids: list | None = None,
                 length_m: float = 0.0, status: str = "CLEAR", override_status: str | None = None,
                 override_by: str | None = None, linked_incident_id: str | None = None,
                 updated_at: str | None = None, id: str = "", created_at: str | None = None,
                 osm_way_id: int | None = None, penalty: float | None = None):
        super().__init__(id, created_at)
        self.name = clean_text(name, "name", 1, 120)
        if not polyline or len(polyline) < 2:
            raise ValidationError("polyline", "needs at least two points")
        self.polyline = [list(validate_coords(p[0], p[1])) for p in polyline]
        self.edge_ids = list(edge_ids or [])
        self.length_m = float(length_m)
        self.status = validate_choice(status, ROAD_STATUSES, "status")
        self.override_status = (validate_choice(override_status, ROAD_STATUSES, "override_status")
                                if override_status else None)
        self.override_by = override_by
        self.linked_incident_id = linked_incident_id
        self.updated_at = updated_at or self.created_at
        self.osm_way_id = osm_way_id
        self.penalty = penalty

    @property
    def effective_status(self) -> str:
        """A dispatcher override wins over crowd votes and reports."""
        return self.override_status or self.status

    @property
    def midpoint(self) -> tuple[float, float]:
        point = self.polyline[len(self.polyline) // 2]
        return (point[0], point[1])

    @property
    def grid_cell(self) -> str:
        return grid_cell(*self.midpoint)

    def set_status(self, status: str, now: datetime | None = None) -> None:
        self.status = validate_choice(status, ROAD_STATUSES, "status")
        self.updated_at = to_iso(now or utc_now())

    def set_override(self, status: str, by: str, now: datetime | None = None) -> None:
        self.override_status = validate_choice(status, ROAD_STATUSES, "override_status")
        self.override_by = by
        self.updated_at = to_iso(now or utc_now())

    def clear_override(self, now: datetime | None = None) -> None:
        self.override_status = None
        self.override_by = None
        self.updated_at = to_iso(now or utc_now())

    def reopen(self, by: str, now: datetime | None = None) -> None:
        """Responder or dispatcher confirms the road is clear again."""
        self.status = "CLEAR"
        self.override_status = None
        self.override_by = by
        self.linked_incident_id = None
        self.updated_at = to_iso(now or utc_now())

    def __str__(self) -> str:
        return f"{self.id} {self.name} {self.effective_status}"


# ---------------------------------------------------------------------------
# Road vote: one citizen's answer to "can vehicles pass here?"
# ---------------------------------------------------------------------------
class RoadVote(Entity):
    PREFIX = "VOT"
    FIELDS = ("id", "segment_id", "user_id", "vote", "created_at")

    def __init__(self, segment_id: str, user_id: str, vote: str, id: str = "", created_at: str | None = None):
        super().__init__(id, created_at)
        self.segment_id = clean_text(segment_id, "segment_id")
        self.user_id = clean_text(user_id, "user_id")
        self.vote = validate_choice(vote, ROAD_STATUSES, "vote")

    def __str__(self) -> str:
        return f"{self.user_id} says {self.segment_id} is {self.vote}"
