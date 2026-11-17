"""Road passability: crowd votes, report impact, dispatcher overrides, auto-reopen."""

from collections import Counter
from datetime import datetime, timedelta
from typing import Callable

from core.analytics import rank_by_distance
from core.constants import (
    AUTO_REOPEN_MIN,
    ROAD_MATCH_RADIUS_M,
    ROAD_SEVERITY,
    ROAD_STATUSES,
    VOTE_COOLDOWN_MIN,
    VOTE_MIN_COUNT,
    VOTE_WINDOW_MIN,
)
from core.decorators import require_role
from core.events import EventBroker
from core.exceptions import ValidationError
from core.geo import cells_around, haversine_m
from core.models import RoadSegment, RoadVote, User, parse_iso, utc_now
from core.validators import validate_choice, validate_coords
from storage import Store

# Called when a report affects a road with no segment yet. Returns a new,
# unsaved RoadSegment for the road at (lat, lng), or None. The road graph
# provides this in milestone M3.
SegmentFactory = Callable[[float, float], RoadSegment | None]


def segment_event(segment: RoadSegment) -> dict:
    return {"id": segment.id, "name": segment.name, "status": segment.effective_status,
            "polyline": segment.polyline, "edge_ids": segment.edge_ids}


def worse(a: str, b: str) -> str:
    return a if ROAD_SEVERITY[a] >= ROAD_SEVERITY[b] else b


class RoadManager:
    def __init__(self, store: Store, broker: EventBroker, segment_factory: SegmentFactory | None = None):
        self.store = store
        self.broker = broker
        self.segment_factory = segment_factory
        broker.subscribe("report.verified", self._on_report_verified)

    # ------------------------------------------------------------------
    # Reading
    # ------------------------------------------------------------------
    def list_segments(self, status: str | None = None) -> list[RoadSegment]:
        segments = self.store.road_segments.all()
        if status:
            wanted = validate_choice(status, ROAD_STATUSES, "status")
            segments = [s for s in segments if s.effective_status == wanted]
        return segments

    def segments_near(self, lat, lng, radius_m: float) -> list[tuple[RoadSegment, float]]:
        """Segments whose nearest polyline point is within ``radius_m``, nearest first."""
        lat, lng = validate_coords(lat, lng)
        found = []
        for segment in self.store.road_segments.find(grid_cell=cells_around(lat, lng, radius_m + 1000)):
            ranked = rank_by_distance(lat, lng, [tuple(p) for p in segment.polyline], limit=1)
            if ranked and ranked[0][1] <= radius_m:
                found.append((segment, ranked[0][1]))
        found.sort(key=lambda pair: pair[1])
        return found

    def blocked_edges(self) -> dict[str, str]:
        """Graph edge ID -> effective status, for every segment that is not clear."""
        statuses = {}
        for segment in self.store.road_segments.all():
            status = segment.effective_status
            if status != "CLEAR":
                for edge_id in segment.edge_ids:
                    statuses[str(edge_id)] = worse(status, statuses.get(str(edge_id), "CLEAR"))
        return statuses

    # ------------------------------------------------------------------
    # Dispatcher tools
    # ------------------------------------------------------------------
    @require_role("DISPATCHER")
    def create_segment(self, actor: User, name: str, polyline: list, edge_ids: list | None = None) -> RoadSegment:
        length = sum(haversine_m(*polyline[i], *polyline[i + 1]) for i in range(len(polyline) - 1))
        segment = RoadSegment(name, polyline, edge_ids=edge_ids, length_m=round(length, 1))
        self.store.road_segments.add(segment)
        self.broker.publish("road.updated", segment_event(segment))
        return segment

    @require_role("DISPATCHER")
    def override(self, actor: User, segment_id: str, status: str, now: datetime | None = None) -> RoadSegment:
        segment = self.store.road_segments.get(segment_id)
        segment.set_override(status, actor.id, now)
        return self._save(segment)

    @require_role("DISPATCHER")
    def clear_override(self, actor: User, segment_id: str, now: datetime | None = None) -> RoadSegment:
        segment = self.store.road_segments.get(segment_id)
        segment.clear_override(now)
        return self._save(segment)

    @require_role("DISPATCHER", "RESPONDER")
    def reopen(self, actor: User, segment_id: str, now: datetime | None = None) -> RoadSegment:
        segment = self.store.road_segments.get(segment_id)
        segment.reopen(actor.id, now)
        return self._save(segment)

    def _save(self, segment: RoadSegment) -> RoadSegment:
        self.store.road_segments.update(segment)
        self.broker.publish("road.updated", segment_event(segment))
        return segment

    # ------------------------------------------------------------------
    # Crowd votes
    # ------------------------------------------------------------------
    @require_role("CITIZEN", "RESPONDER", "DISPATCHER")
    def vote(self, actor: User, segment_id: str, choice: str, now: datetime | None = None) -> RoadSegment:
        """Record "can vehicles pass?" and update the segment when enough people agree."""
        now = now or utc_now()
        segment = self.store.road_segments.get(segment_id)
        choice = validate_choice(choice, ROAD_STATUSES, "vote")
        cooldown = now - timedelta(minutes=VOTE_COOLDOWN_MIN)
        for old in self.store.road_votes.find(segment_id=segment_id, user_id=actor.id):
            if parse_iso(old.created_at) > cooldown:
                raise ValidationError("vote", f"you already voted on this road in the last {VOTE_COOLDOWN_MIN} minutes")
        self.store.road_votes.add(RoadVote(segment_id, actor.id, choice, created_at=now.isoformat(timespec="seconds")))

        decided = self.crowd_status(segment_id, now)
        if decided and decided != segment.status:
            segment.set_status(decided, now)
            self._save(segment)
        return segment

    def crowd_status(self, segment_id: str, now: datetime | None = None) -> str | None:
        """Majority of recent votes, or None if too few. A tie goes to the more serious status."""
        since = (now or utc_now()) - timedelta(minutes=VOTE_WINDOW_MIN)
        recent = [v.vote for v in self.store.road_votes.find(segment_id=segment_id) if parse_iso(v.created_at) > since]
        if len(recent) < VOTE_MIN_COUNT:
            return None
        counts = Counter(recent)
        top = max(counts.values())
        tied = [status for status, n in counts.items() if n == top]
        return max(tied, key=lambda s: ROAD_SEVERITY[s])

    # ------------------------------------------------------------------
    # Reports and resolved incidents
    # ------------------------------------------------------------------
    def _on_report_verified(self, topic: str, payload: dict) -> None:
        impact = payload.get("road_impact", "NONE")
        if impact == "NONE":
            return
        self.apply_impact(payload["lat"], payload["lng"], impact, payload.get("incident_id"))

    def apply_impact(self, lat: float, lng: float, impact: str, incident_id: str | None,
                     now: datetime | None = None) -> list[RoadSegment]:
        """Mark roads near a verified report as PARTIAL or BLOCKED (never less serious)."""
        impact = validate_choice(impact, ("PARTIAL", "BLOCKED"), "road_impact")
        segments = [s for s, _ in self.segments_near(lat, lng, ROAD_MATCH_RADIUS_M)]
        if not segments and self.segment_factory:
            new_segment = self.segment_factory(lat, lng)
            if new_segment is not None:
                self.store.road_segments.add(new_segment)
                segments = [new_segment]
        for segment in segments:
            segment.set_status(worse(impact, segment.status), now)
            segment.linked_incident_id = incident_id
            self._save(segment)
        if incident_id and segments:
            incident = self.store.incidents.get(incident_id)
            for segment in segments:
                if segment.id not in incident.road_segment_ids:
                    incident.road_segment_ids.append(segment.id)
            self.store.incidents.update(incident)
        return segments

    def auto_reopen(self, now: datetime | None = None) -> list[RoadSegment]:
        """Clear roads whose incident was resolved over 30 minutes ago with no recent bad votes."""
        now = now or utc_now()
        quiet_since = now - timedelta(minutes=AUTO_REOPEN_MIN)
        reopened = []
        for segment in self.store.road_segments.all():
            if not segment.linked_incident_id or segment.override_status:
                continue
            incident = self.store.incidents.get(segment.linked_incident_id)
            if incident.status != "RESOLVED" or not incident.resolved_at:
                continue
            if parse_iso(incident.resolved_at) > quiet_since:
                continue
            bad_votes = [v for v in self.store.road_votes.find(segment_id=segment.id)
                         if v.vote != "CLEAR" and parse_iso(v.created_at) > quiet_since]
            if bad_votes:
                continue
            segment.reopen("system", now)
            reopened.append(self._save(segment))
        return reopened
