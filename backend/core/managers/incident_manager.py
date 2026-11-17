"""Reports and incidents: submit, triage, verify, merge, dispatch, resolve."""

from datetime import datetime, timedelta

from core.analytics import breakdown, rank_by_distance, response_times
from core.constants import (
    DUPLICATE_RADIUS_M,
    DUPLICATE_WINDOW_MIN,
    GUEST_REPORTS_PER_HOUR,
    OPEN_STATUSES,
    REPORT_STATUSES,
    ROAD_SEVERITY,
    UNITS_FOR,
    URGENCY_LEVELS,
    URGENCY_RANK,
    CATEGORIES,
)
from core.decorators import profile_stage, require_role
from core.events import EventBroker
from core.exceptions import (
    InvalidTransitionError,
    PermissionDeniedError,
    ValidationError,
)
from core.geo import cells_around
from core.models import Incident, Report, ResponseUnit, User, parse_iso, to_iso, utc_now
from core.payloads import incident_event, report_event, unit_event
from core.triage import BaseTriageEngine
from core.validators import clean_text, parse_float, validate_choice, validate_coords
from storage import Store


class IncidentManager:
    def __init__(self, store: Store, triage: BaseTriageEngine, broker: EventBroker):
        self.store = store
        self.triage = triage
        self.broker = broker

    # ==================================================================
    # Citizen side
    # ==================================================================
    @profile_stage("submit_report")
    def submit_report(self, actor: User | None, category: str, urgency: str, description: str,
                      lat, lng, road_impact: str = "NONE", area: str = "", photo_path: str | None = None,
                      device_id: str | None = None, now: datetime | None = None) -> Report:
        """Save a new report, flag likely duplicates and give it a priority score."""
        now = now or utc_now()
        if actor is None:
            device_id = clean_text(device_id, "device_id", 3, 80)
            self._check_guest_limit(device_id, now)
        report = Report(category, urgency, description, lat, lng, road_impact=road_impact,
                        reporter_id=actor.id if actor else None, device_id=device_id,
                        area=area, photo_path=photo_path, created_at=to_iso(now))

        similar = self.find_similar(report)
        if similar:
            nearest = similar[0][0]
            report.duplicate_of_hint = nearest.incident_id or nearest.id

        result = self.triage.assess(report, duplicate_count=len(similar))
        report.set_priority(result.score, f"system:{self.triage.name}", now)
        report.history[-1]["note"] += " - " + "; ".join(result.reasons)

        self.store.reports.add(report)
        self.broker.publish("report.created", report_event(report))
        return report

    def _check_guest_limit(self, device_id: str, now: datetime) -> None:
        hour_ago = now - timedelta(hours=1)
        recent = [r for r in self.store.reports.find(device_id=device_id) if parse_iso(r.created_at) > hour_ago]
        if len(recent) >= GUEST_REPORTS_PER_HOUR:
            raise PermissionDeniedError(
                f"Guests can send {GUEST_REPORTS_PER_HOUR} reports per hour. Please log in to send more.")

    def find_similar(self, report: Report) -> list[tuple[Report, float]]:
        """Open reports of the same category within 150 m and 30 minutes, nearest first."""
        created = parse_iso(report.created_at)
        window = timedelta(minutes=DUPLICATE_WINDOW_MIN)
        candidates = []
        for other in self.store.reports.find(category=report.category, status=list(OPEN_STATUSES),
                                             grid_cell=cells_around(report.lat, report.lng, DUPLICATE_RADIUS_M)):
            if other.id != report.id and abs(parse_iso(other.created_at) - created) <= window:
                candidates.append(other)
        ranked = rank_by_distance(report.lat, report.lng, [c.location for c in candidates],
                                  max_m=DUPLICATE_RADIUS_M)
        return [(candidates[index], metres) for index, metres in ranked]

    def get_report(self, actor: User | None, report_id: str) -> Report:
        report = self.store.reports.get(report_id)
        if actor and (actor.role == "DISPATCHER" or actor.id == report.reporter_id):
            return report
        raise PermissionDeniedError("You can only view your own reports")

    @require_role("CITIZEN", "DISPATCHER", "RESPONDER")
    def my_reports(self, actor: User, status: str | None = None, category: str | None = None,
                   keyword: str | None = None) -> list[Report]:
        """The actor's own reports, newest first, with optional filters."""
        results = []
        for report in self.store.reports.find(reporter_id=actor.id):
            if status and report.status != validate_choice(status, REPORT_STATUSES, "status"):
                continue
            if category and report.category != validate_choice(category, CATEGORIES, "category"):
                continue
            if keyword and keyword.lower() not in (report.description + " " + report.area).lower():
                continue
            results.append(report)
        results.sort(key=lambda r: r.created_at, reverse=True)
        return results

    @require_role("CITIZEN", "DISPATCHER", "RESPONDER")
    def add_followup(self, actor: User, report_id: str, note: str, photo_path: str | None = None,
                     now: datetime | None = None) -> Report:
        """The reporter adds a note (and optionally a photo) while the report is open."""
        report = self.store.reports.get(report_id)
        if report.reporter_id != actor.id:
            raise PermissionDeniedError("You can only update your own reports")
        if not report.is_open:
            raise InvalidTransitionError(f"Report {report.id} is closed")
        report.add_history("FOLLOW_UP", actor.id, clean_text(note, "note", 3, 300), now)
        if photo_path:
            report.history[-1]["photo"] = photo_path
        self.store.reports.update(report)
        self.broker.publish("report.updated", report_event(report))
        return report

    def nearby_alerts(self, lat, lng, radius_km: float = 5, category: str | None = None,
                      ) -> list[tuple[Incident, float]]:
        """Verified, still-open incidents near a point (public, no login needed)."""
        lat, lng = validate_coords(lat, lng)
        radius_m = parse_float(radius_km, "radius_km") * 1000
        if not 0 < radius_m <= 20_000:
            raise ValidationError("radius_km", "must be between 0 and 20")
        filters = {"status": ["VERIFIED", "DISPATCHED"], "grid_cell": cells_around(lat, lng, radius_m)}
        if category:
            filters["category"] = validate_choice(category, CATEGORIES, "category")
        incidents = self.store.incidents.find(**filters)
        ranked = rank_by_distance(lat, lng, [(i.centroid_lat, i.centroid_lng) for i in incidents], max_m=radius_m)
        return [(incidents[index], metres) for index, metres in ranked]

    # ==================================================================
    # Dispatcher side: feed and lifecycle
    # ==================================================================
    @require_role("DISPATCHER")
    def feed(self, actor: User, status: str | None = None, category: str | None = None,
             keyword: str | None = None, duplicates_only: bool = False) -> list[Report]:
        """Reports for the live feed: open ones by default, highest priority first."""
        statuses = [validate_choice(status, REPORT_STATUSES, "status")] if status else list(OPEN_STATUSES)
        filters = {"status": statuses}
        if category:
            filters["category"] = validate_choice(category, CATEGORIES, "category")
        results = []
        for report in self.store.reports.find(**filters):
            if duplicates_only and not report.duplicate_of_hint:
                continue
            if keyword and keyword.lower() not in f"{report.id} {report.area} {report.description}".lower():
                continue
            results.append(report)
        results.sort(key=lambda r: (-(r.priority_score or 0), r.created_at))
        return results

    @require_role("DISPATCHER")
    def incidents(self, actor: User, status: str | None = None) -> list[Incident]:
        statuses = [validate_choice(status, REPORT_STATUSES, "status")] if status else list(OPEN_STATUSES)
        items = self.store.incidents.find(status=statuses)
        items.sort(key=lambda i: (-URGENCY_RANK[i.priority], i.created_at))
        return items

    @require_role("DISPATCHER", "RESPONDER")
    def get_incident(self, actor: User, incident_id: str) -> tuple[Incident, list[Report]]:
        """An incident and its reports. Responders only see the one assigned to their unit."""
        incident = self.store.incidents.get(incident_id)
        if actor.role == "RESPONDER":
            unit = self.store.units.get(incident.assigned_unit_id) if incident.assigned_unit_id else None
            if unit is None or unit.user_id != actor.id:
                raise PermissionDeniedError("You can only view your own mission")
        return incident, self._reports_of(incident)

    def _reports_of(self, incident: Incident) -> list[Report]:
        return [self.store.reports.get(rid) for rid in incident.report_ids]

    def _move_report(self, report: Report, target: str, actor: str, note: str, now: datetime) -> None:
        """Walk a report forward or back to the incident's status, one legal step at a time."""
        path = {
            ("SUBMITTED", "VERIFIED"): ["VERIFIED"],
            ("SUBMITTED", "DISPATCHED"): ["VERIFIED", "DISPATCHED"],
            ("SUBMITTED", "RESOLVED"): ["VERIFIED", "RESOLVED"],
            ("VERIFIED", "DISPATCHED"): ["DISPATCHED"],
            ("VERIFIED", "RESOLVED"): ["RESOLVED"],
            ("DISPATCHED", "RESOLVED"): ["RESOLVED"],
            ("DISPATCHED", "VERIFIED"): ["VERIFIED"],
        }
        if report.status == target:
            return
        steps = path.get((report.status, target))
        if steps is None:
            raise InvalidTransitionError(f"Report {report.id} cannot follow its incident to {target}")
        for step in steps:
            report.change_status(step, actor, note, now)

    @require_role("DISPATCHER")
    def verify(self, actor: User, report_id: str, now: datetime | None = None) -> Incident:
        """Confirm a report is real and open an incident for it."""
        now = now or utc_now()
        report = self.store.reports.get(report_id)
        with self.store.db.transaction():
            report.change_status("VERIFIED", actor.id, now=now)
            incident = Incident(report.category, report.lat, report.lng, report_ids=[report.id],
                                priority=report.priority or "LOW", created_at=report.created_at)
            incident.change_status("VERIFIED", now)
            self.store.incidents.add(incident)
            report.incident_id = incident.id
            self.store.reports.update(report)
        self.broker.publish("incident.created", incident_event(incident))
        self.broker.publish("report.verified", {**report_event(report), "road_impact": report.road_impact})
        return incident

    @require_role("DISPATCHER")
    def reject(self, actor: User, report_id: str, reason: str, now: datetime | None = None) -> Report:
        now = now or utc_now()
        reason = clean_text(reason, "reason", 3, 200)
        report = self.store.reports.get(report_id)
        with self.store.db.transaction():
            report.change_status("REJECTED", actor.id, reason, now)
            if report.incident_id:
                incident = self.store.incidents.get(report.incident_id)
                incident.report_ids.remove(report.id)
                if not incident.report_ids:
                    incident.change_status("REJECTED", now)
                self.store.incidents.update(incident)
            self.store.reports.update(report)
        self.broker.publish("report.updated", report_event(report))
        return report

    @require_role("DISPATCHER")
    def set_priority(self, actor: User, incident_id: str, priority: str, now: datetime | None = None) -> Incident:
        """Dispatcher override of an incident's priority."""
        now = now or utc_now()
        priority = validate_choice(priority, URGENCY_LEVELS, "priority")
        incident = self.store.incidents.get(incident_id)
        if not incident.is_open:
            raise InvalidTransitionError(f"Incident {incident.id} is closed")
        with self.store.db.transaction():
            incident.priority = priority
            self.store.incidents.update(incident)
            for report in self._reports_of(incident):
                report.priority = priority
                report.add_history("PRIORITY_OVERRIDE", actor.id, priority, now)
                self.store.reports.update(report)
        self.broker.publish("incident.updated", incident_event(incident))
        return incident

    @require_role("DISPATCHER")
    def merge(self, actor: User, report_id: str, incident_id: str, now: datetime | None = None) -> Incident:
        """Attach a duplicate report to an existing incident."""
        now = now or utc_now()
        report = self.store.reports.get(report_id)
        target = self.store.incidents.get(incident_id)
        if not target.is_open or not report.is_open:
            raise InvalidTransitionError("Only open reports and incidents can be merged")
        if report.incident_id == target.id:
            raise ValidationError("report", f"{report.id} is already part of {target.id}")
        with self.store.db.transaction():
            if report.incident_id:                       # the report had its own incident
                old = self.store.incidents.get(report.incident_id)
                if old.report_count > 1:
                    raise ValidationError("report", f"{report.id} belongs to {old.id}, which has other reports")
                if old.status == "DISPATCHED":
                    raise InvalidTransitionError(f"Recall the unit on {old.id} before merging it")
                old.report_ids.remove(report.id)
                old.change_status("REJECTED", now)
                self.store.incidents.update(old)
            self._move_report(report, target.status, actor.id, f"merged into {target.id}", now)
            report.incident_id = target.id
            self.store.reports.update(report)

            target.add_report(report.id)
            reports = self._reports_of(target)
            target.recompute_centroid([r.location for r in reports])
            worst = max((r.priority or "LOW" for r in reports), key=lambda p: URGENCY_RANK[p])
            if URGENCY_RANK[worst] > URGENCY_RANK[target.priority]:
                target.priority = worst
            self.store.incidents.update(target)
        self.broker.publish("incident.updated", incident_event(target))
        return target

    # ==================================================================
    # Dispatch
    # ==================================================================
    @require_role("DISPATCHER")
    def nearest_units(self, actor: User, incident_id: str, limit: int = 5) -> list[tuple[ResponseUnit, float]]:
        """Available units of a suitable type, nearest first (straight-line distance)."""
        incident = self.store.incidents.get(incident_id)
        units = self.store.units.find(status="AVAILABLE", on_duty=True,
                                      unit_type=list(UNITS_FOR[incident.category]))
        ranked = rank_by_distance(incident.centroid_lat, incident.centroid_lng,
                                  [(u.lat, u.lng) for u in units], limit=limit)
        return [(units[index], metres) for index, metres in ranked]

    @require_role("DISPATCHER")
    def assign(self, actor: User, incident_id: str, unit_id: str, now: datetime | None = None) -> Incident:
        now = now or utc_now()
        incident = self.store.incidents.get(incident_id)
        unit = self.store.units.get(unit_id)
        if unit.unit_type not in UNITS_FOR[incident.category]:
            raise ValidationError("unit", f"a {unit.unit_type} cannot handle a {incident.category} incident")
        with self.store.db.transaction():
            unit.assign(incident.id)
            incident.change_status("DISPATCHED", now)
            incident.assigned_unit_id = unit.id
            for report in self._reports_of(incident):
                self._move_report(report, "DISPATCHED", actor.id, f"unit {unit.unit_code}", now)
                self.store.reports.update(report)
            self.store.units.update(unit)
            self.store.incidents.update(incident)
        self.broker.publish("incident.updated", incident_event(incident))
        self.broker.publish("unit.updated", unit_event(unit))
        self.broker.publish("mission.assigned", {"unit_id": unit.id, "user_id": unit.user_id,
                                                 "incident": incident_event(incident)})
        return incident

    @require_role("DISPATCHER")
    def recall(self, actor: User, incident_id: str, now: datetime | None = None) -> Incident:
        now = now or utc_now()
        incident = self.store.incidents.get(incident_id)
        if incident.status != "DISPATCHED":
            raise InvalidTransitionError(f"Incident {incident.id} has no unit to recall")
        unit = self.store.units.get(incident.assigned_unit_id)
        with self.store.db.transaction():
            unit.release()
            incident.change_status("VERIFIED", now)
            for report in self._reports_of(incident):
                self._move_report(report, "VERIFIED", actor.id, f"unit {unit.unit_code} recalled", now)
                self.store.reports.update(report)
            self.store.units.update(unit)
            self.store.incidents.update(incident)
        self.broker.publish("incident.updated", incident_event(incident))
        self.broker.publish("unit.updated", unit_event(unit))
        return incident

    @require_role("DISPATCHER", "RESPONDER")
    def resolve(self, actor: User, incident_id: str, now: datetime | None = None) -> Incident:
        """Close an incident. A responder may only close the one assigned to their unit."""
        now = now or utc_now()
        incident = self.store.incidents.get(incident_id)
        unit = self.store.units.get(incident.assigned_unit_id) if incident.assigned_unit_id else None
        if actor.role == "RESPONDER" and (unit is None or unit.user_id != actor.id):
            raise PermissionDeniedError("Responders can only resolve their own mission")
        with self.store.db.transaction():
            incident.change_status("RESOLVED", now)
            for report in self._reports_of(incident):
                self._move_report(report, "RESOLVED", actor.id, "", now)
                self.store.reports.update(report)
            if unit is not None and unit.current_incident_id == incident.id:
                unit.release()
                self.store.units.update(unit)
            self.store.incidents.update(incident)
        self.broker.publish("incident.resolved", incident_event(incident))
        if unit is not None:
            self.broker.publish("unit.updated", unit_event(unit))
        return incident

    # ==================================================================
    # Analysis
    # ==================================================================
    @require_role("DISPATCHER")
    def summary(self, actor: User) -> dict:
        """Counts, percentages and response-time statistics for the analytics screen."""
        reports = self.store.reports.all()
        incidents = self.store.incidents.all()
        segments = self.store.road_segments.all()
        open_incidents = [i for i in incidents if i.is_open]
        return {
            "kpis": {
                "active_incidents": len(open_incidents),
                "critical_incidents": sum(1 for i in open_incidents if i.priority == "CRITICAL"),
                "available_units": self.store.units.count(status="AVAILABLE", on_duty=True),
                "total_units": self.store.units.count(),
                "blocked_roads": sum(1 for s in segments if ROAD_SEVERITY[s.effective_status] == 2),
                "reports_total": len(reports),
                "unverified_reports": sum(1 for r in reports if r.status == "SUBMITTED"),
            },
            "reports_by_category": breakdown([r.category for r in reports]),
            "reports_by_status": breakdown([r.status for r in reports]),
            "reports_by_area": breakdown([r.area or "unknown" for r in reports]),
            "incidents_by_priority": breakdown([i.priority for i in open_incidents]),
            "response_minutes": response_times(incidents),
        }
