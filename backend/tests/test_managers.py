from datetime import datetime, timedelta, timezone

import pytest

from core.app import UddharApp
from core.exceptions import (
    AuthenticationError,
    DuplicateIdError,
    InvalidTransitionError,
    PermissionDeniedError,
    ValidationError,
)
from core.models import User
from core.triage import RuleTriageEngine
from core.models import Report

from conftest import LAT, LNG

NOW = datetime(2026, 11, 18, 9, 0, tzinfo=timezone.utc)


@pytest.fixture
def world(tmp_path):
    """Empty app with one dispatcher, one citizen, one responder and two units."""
    with UddharApp(tmp_path / "w.db", seed_dir=None) as app:
        boss = User("Nusrat Jahan", "01711000001", "DISPATCHER")
        boss.set_password("dispatch123")
        app.store.users.add(boss)
        citizen = app.auth.register("Rahim Uddin", "01811000002", "citizen123")
        responder = app.auth.register("Karim Mollah", "01611000005", "responder123", "RESPONDER", actor=boss)
        fire = app.units.add_unit(boss, "F-01", "FIRE_ENGINE", LAT + 0.01, LNG, user_id=responder.id)
        app.units.add_unit(boss, "A-01", "AMBULANCE", LAT, LNG + 0.005)
        yield app, boss, citizen, responder, fire


def fire_report(app, citizen, now=NOW, text="Smoke and fire, people trapped on the roof", **kw):
    return app.incidents.submit_report(citizen, "FIRE", "HIGH", text, LAT, LNG, now=now, **kw)


# ------------------------------------------------------------------ auth
def test_register_login_and_lockout(world):
    app, boss, citizen, *_ = world
    token, user = app.auth.login("01811000002", "citizen123", NOW)
    assert app.auth.user_for_token(token, NOW).id == citizen.id
    with pytest.raises(DuplicateIdError):
        app.auth.register("Someone Else", "+8801811000002", "another123")
    for _ in range(5):
        with pytest.raises(AuthenticationError):
            app.auth.login("01811000002", "wrong-pass1", NOW)
    with pytest.raises(AuthenticationError, match="locked"):
        app.auth.login("01811000002", "citizen123", NOW)
    app.auth.logout(token)
    with pytest.raises(AuthenticationError):
        app.auth.user_for_token(token, NOW)


def test_only_dispatcher_creates_staff(world):
    app, _, citizen, *_ = world
    with pytest.raises(PermissionDeniedError):
        app.auth.register("Fake Staff", "01911000009", "staff1234", "DISPATCHER")
    with pytest.raises(PermissionDeniedError):
        app.auth.register("Fake Staff", "01911000009", "staff1234", "RESPONDER", actor=citizen)


# ------------------------------------------------------------------ triage
def test_rule_engine_score():
    report = Report("FIRE", "HIGH", "Fire on the third floor, people trapped", LAT, LNG, road_impact="PARTIAL")
    result = RuleTriageEngine().assess(report, duplicate_count=2)
    # 0.4*70 + 0.3*100 + 0.2*50 + 0.1*50 = 73.0
    assert result.score == 73.0 and result.priority == "HIGH"
    assert any("trapped" in reason for reason in result.reasons)


def test_submit_scores_and_flags_duplicates(world):
    app, _, citizen, *_ = world
    first = fire_report(app, citizen)
    second = fire_report(app, citizen, NOW + timedelta(minutes=5))
    far_later = fire_report(app, citizen, NOW + timedelta(minutes=50))
    assert first.priority_score is not None and first.duplicate_of_hint is None
    assert second.duplicate_of_hint == first.id
    assert second.priority_score > first.priority_score          # duplicates raise the score
    assert far_later.duplicate_of_hint is None                   # outside the 30-minute window


def test_guest_limit(world):
    app, *_ = world
    for minute in range(3):
        app.incidents.submit_report(None, "FLOOD", "LOW", "Water rising on the road here", LAT, LNG,
                                    device_id="phone-1", now=NOW + timedelta(minutes=minute))
    with pytest.raises(PermissionDeniedError):
        app.incidents.submit_report(None, "FLOOD", "LOW", "Water rising on the road here", LAT, LNG,
                                    device_id="phone-1", now=NOW + timedelta(minutes=4))
    with pytest.raises(ValidationError):
        app.incidents.submit_report(None, "FLOOD", "LOW", "Water rising on the road here", LAT, LNG)


# ------------------------------------------------------------------ lifecycle
def test_full_lifecycle(world):
    app, boss, citizen, responder, fire = world
    report = fire_report(app, citizen)
    with pytest.raises(PermissionDeniedError):
        app.incidents.verify(citizen, report.id)
    incident = app.incidents.verify(boss, report.id, NOW)

    ranked = app.incidents.nearest_units(boss, incident.id)
    assert [u.unit_code for u, _ in ranked] == ["F-01"]          # ambulance cannot fight fire
    with pytest.raises(ValidationError):
        app.incidents.assign(boss, incident.id, app.store.units.find(unit_code="A-01")[0].id)

    app.incidents.assign(boss, incident.id, fire.id, NOW + timedelta(minutes=3))
    unit, mission, reports = app.units.my_mission(responder)
    assert mission.id == incident.id and reports[0].status == "DISPATCHED"
    with pytest.raises(InvalidTransitionError):
        app.units.set_duty(responder, False)

    app.units.arrived(responder)
    app.units.complete_mission(responder, NOW + timedelta(minutes=40))
    assert app.store.incidents.get(incident.id).status == "RESOLVED"
    assert app.store.reports.get(report.id).status == "RESOLVED"
    assert app.store.units.get(fire.id).is_available

    events = [topic for topic, _ in app.broker.history]
    start = events.index("report.created")
    assert events[start + 1] == "incident.created" and "mission.assigned" in events[start:]


def test_recall_returns_everything_to_verified(world):
    app, boss, citizen, _, fire = world
    incident = app.incidents.verify(boss, fire_report(app, citizen).id, NOW)
    app.incidents.assign(boss, incident.id, fire.id, NOW)
    app.incidents.recall(boss, incident.id, NOW)
    assert app.store.incidents.get(incident.id).status == "VERIFIED"
    assert app.store.units.get(fire.id).is_available


def test_merge_duplicate_into_incident(world):
    app, boss, citizen, *_ = world
    first = fire_report(app, citizen)
    second = fire_report(app, citizen, NOW + timedelta(minutes=4))
    incident = app.incidents.verify(boss, first.id, NOW)
    merged = app.incidents.merge(boss, second.id, incident.id, NOW)
    assert merged.report_ids == [first.id, second.id]
    assert app.store.reports.get(second.id).status == "VERIFIED"
    with pytest.raises(ValidationError):
        app.incidents.merge(boss, second.id, incident.id, NOW)


def test_reject_needs_reason(world):
    app, boss, citizen, *_ = world
    report = fire_report(app, citizen)
    with pytest.raises(ValidationError):
        app.incidents.reject(boss, report.id, "  ")
    assert app.incidents.reject(boss, report.id, "prank call").status == "REJECTED"


def test_citizen_sees_only_own_reports(world):
    app, boss, citizen, responder, _ = world
    report = fire_report(app, citizen)
    assert app.incidents.get_report(citizen, report.id) == report
    with pytest.raises(PermissionDeniedError):
        app.incidents.get_report(responder, report.id)
    assert app.incidents.my_reports(citizen, keyword="trapped") == [report]
    assert app.incidents.my_reports(citizen, status="resolved") == []


def test_nearby_alerts_only_verified(world):
    app, boss, citizen, *_ = world
    report = fire_report(app, citizen)
    assert app.incidents.nearby_alerts(LAT, LNG, 2) == []
    incident = app.incidents.verify(boss, report.id, NOW)
    alerts = app.incidents.nearby_alerts(LAT + 0.005, LNG, 2)
    assert alerts[0][0].id == incident.id and 500 < alerts[0][1] < 600


# ------------------------------------------------------------------ units
def test_unit_codes_unique_and_busy_units_protected(world):
    app, boss, citizen, _, fire = world
    with pytest.raises(DuplicateIdError):
        app.units.add_unit(boss, "f-01", "FIRE_ENGINE", LAT, LNG)
    incident = app.incidents.verify(boss, fire_report(app, citizen).id, NOW)
    app.incidents.assign(boss, incident.id, fire.id, NOW)
    with pytest.raises(InvalidTransitionError):
        app.units.delete_unit(boss, fire.id)
    updated = app.units.update_unit(boss, fire.id, zone="Tejgaon")
    assert updated.zone == "Tejgaon"


# ------------------------------------------------------------------ roads
def test_report_blocks_road_and_auto_reopen(world):
    app, boss, citizen, _, fire = world
    road = app.roads.create_segment(boss, "Kazi Nazrul Islam Avenue",
                                    [[LAT - 0.0003, LNG], [LAT + 0.0003, LNG]], edge_ids=["e1", "e2"])
    report = fire_report(app, citizen, road_impact="BLOCKED")
    incident = app.incidents.verify(boss, report.id, NOW)
    assert app.store.road_segments.get(road.id).status == "BLOCKED"
    assert app.roads.blocked_edges() == {"e1": "BLOCKED", "e2": "BLOCKED"}
    assert app.store.incidents.get(incident.id).road_segment_ids == [road.id]

    app.incidents.resolve(boss, incident.id, NOW + timedelta(minutes=10))
    assert app.roads.auto_reopen(NOW + timedelta(minutes=20)) == []          # too soon
    assert [s.id for s in app.roads.auto_reopen(NOW + timedelta(minutes=45))] == [road.id]
    assert app.store.road_segments.get(road.id).status == "CLEAR"


def test_crowd_votes_need_three_and_cooldown(world):
    app, boss, citizen, responder, _ = world
    road = app.roads.create_segment(boss, "Mirpur Road", [[LAT, LNG], [LAT + 0.001, LNG]])
    other = app.auth.register("Farhana Akter", "farhana@example.com", "citizen123")
    app.roads.vote(citizen, road.id, "blocked", NOW)
    with pytest.raises(ValidationError):
        app.roads.vote(citizen, road.id, "blocked", NOW + timedelta(minutes=5))
    app.roads.vote(other, road.id, "partial", NOW)
    assert app.store.road_segments.get(road.id).status == "CLEAR"          # only two votes
    app.roads.vote(responder, road.id, "blocked", NOW)
    assert app.store.road_segments.get(road.id).status == "BLOCKED"
    app.roads.override(boss, road.id, "PARTIAL", NOW)
    assert app.store.road_segments.get(road.id).effective_status == "PARTIAL"


# ------------------------------------------------------------------ analysis
def test_summary_on_seed(app):
    boss = app.store.users.get("USR-0001")
    summary = app.incidents.summary(boss)
    assert summary["kpis"]["reports_total"] == 30
    assert abs(sum(v["percent"] for v in summary["reports_by_category"].values()) - 100) < 0.5
    stats = summary["response_minutes"]["report_to_resolve"]
    assert stats["count"] == 9 and stats["min"] <= stats["median"] <= stats["max"]
