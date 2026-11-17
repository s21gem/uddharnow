from datetime import datetime, timedelta, timezone

import pytest

from core.exceptions import InvalidTransitionError, ValidationError
from core.models import Incident, Report, ResponseUnit, RoadSegment, RoadVote, User, priority_band

from conftest import LAT, LNG


def test_report_round_trip(report):
    copy = Report.from_dict(report.to_dict())
    assert copy == report
    assert copy.history is not report.history          # deep copy, not shared


def test_report_starts_submitted_with_history(report):
    assert report.status == "SUBMITTED"
    assert report.history[0]["action"] == "SUBMITTED"
    assert report.is_open


def test_report_legal_and_illegal_transitions(report):
    report.change_status("VERIFIED", "USR-0001")
    report.change_status("DISPATCHED", "USR-0001")
    report.change_status("RESOLVED", "USR-0005")
    assert not report.is_open
    assert [h["action"] for h in report.history] == ["SUBMITTED", "VERIFIED", "DISPATCHED", "RESOLVED"]
    with pytest.raises(InvalidTransitionError):
        report.change_status("SUBMITTED", "USR-0001")


def test_report_cannot_skip_verification(report):
    with pytest.raises(InvalidTransitionError):
        report.change_status("DISPATCHED", "USR-0001")


@pytest.mark.parametrize("field,value", [
    ("category", "VOLCANO"), ("reported_urgency", "EXTREME"), ("description", "hi"), ("lat", 40.0),
])
def test_report_rejects_bad_input(field, value):
    data = dict(category="FIRE", reported_urgency="HIGH", description="Smoke from a building",
                lat=LAT, lng=LNG)
    data[field] = value
    with pytest.raises(ValidationError):
        Report(**data)


@pytest.mark.parametrize("score,band", [(0, "LOW"), (24.9, "LOW"), (25, "MEDIUM"), (50, "HIGH"),
                                        (74.9, "HIGH"), (75, "CRITICAL"), (100, "CRITICAL")])
def test_priority_band(score, band):
    assert priority_band(score) == band


def test_set_priority_clamps(report):
    report.set_priority(130, "USR-0001")
    assert report.priority_score == 100 and report.priority == "CRITICAL"


def test_from_dict_reports_missing_fields():
    with pytest.raises(ValidationError, match="incomplete"):
        Report.from_dict({"category": "FIRE"})


def test_incident_timestamps_and_recall():
    incident = Incident("FIRE", LAT, LNG, report_ids=["REP-0001"])
    incident.change_status("VERIFIED")
    incident.change_status("DISPATCHED")
    incident.assigned_unit_id = "UNT-0001"
    assert incident.verified_at and incident.dispatched_at
    incident.change_status("VERIFIED")                     # recall
    assert incident.assigned_unit_id is None and incident.dispatched_at is None


def test_incident_merge_and_centroid():
    incident = Incident("FLOOD", LAT, LNG, report_ids=["REP-0001"])
    incident.add_report("REP-0002")
    incident.add_report("REP-0002")                       # no duplicates
    incident.recompute_centroid([(23.75, 90.39), (23.76, 90.40)])
    assert incident.report_count == 2
    assert incident.centroid_lat == pytest.approx(23.755)


def test_unit_mission_cycle(unit):
    unit.assign("INC-0001")
    assert unit.status == "EN_ROUTE" and not unit.is_available
    with pytest.raises(InvalidTransitionError):
        unit.assign("INC-0002")
    with pytest.raises(InvalidTransitionError):
        unit.set_duty(False)                               # on a mission
    unit.arrive()
    unit.release()
    assert unit.is_available and unit.current_incident_id is None


def test_unit_duty_switch(unit):
    unit.set_duty(False)
    assert unit.status == "OFFLINE" and not unit.is_available
    unit.set_duty(True)
    assert unit.is_available


def test_user_lockout(user):
    now = datetime(2026, 11, 18, 10, 0, tzinfo=timezone.utc)
    assert user.check_password("citizen123")
    for _ in range(5):
        user.record_failed_login(now)
    assert user.is_locked(now)
    assert not user.is_locked(now + timedelta(minutes=6))
    assert "password_hash" not in user.public_dict()


def test_road_segment_override_wins():
    seg = RoadSegment("Kazi Nazrul Islam Avenue", [[23.7509, 90.3935], [23.7480, 90.3940]])
    seg.set_status("BLOCKED")
    seg.set_override("PARTIAL", "USR-0001")
    assert seg.effective_status == "PARTIAL"
    seg.reopen("USR-0005")
    assert seg.effective_status == "CLEAR" and seg.override_status is None
    with pytest.raises(ValidationError):
        RoadSegment("Too short", [[23.75, 90.39]])


def test_road_vote_choice():
    assert RoadVote("SEG-0001", "USR-0002", "blocked").vote == "BLOCKED"
    with pytest.raises(ValidationError):
        RoadVote("SEG-0001", "USR-0002", "maybe")
