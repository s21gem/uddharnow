"""Build the fictional sample data in data/seed/*.json.

Run from the backend folder:  python tools/make_seed.py

The output is the same every time (fixed random seed), so the JSON files can
be committed and the demo always starts from the same city state.
All people, phone numbers and events are invented. Area positions are
approximate centres of real Dhaka neighbourhoods.
"""

import random
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from core.constants import UNITS_FOR, URGENCY_POINTS  # noqa: E402
from core.models import Incident, Report, ResponseUnit, User, to_iso  # noqa: E402
from core.paths import SEED_DIR  # noqa: E402
from core.places import DHAKA_AREAS  # noqa: E402
from storage.json_io import save_json  # noqa: E402

RNG = random.Random(2026)
START = datetime(2026, 11, 10, 0, 0, tzinfo=timezone.utc)

AREAS = DHAKA_AREAS

DESCRIPTIONS = {
    "FIRE": [
        "Smoke coming out of the third floor of a garment building near {area}; people on the roof.",
        "Fire in a shop row near {area} bazar, flames spreading to the next shop.",
        "{area} er kache ekta building e agun legeche, onek dhoya.",
    ],
    "FLOOD": [
        "Knee-deep waterlogging on the main road at {area} after rain; rickshaws stuck.",
        "Water entering ground-floor houses near {area}, elderly residents need help.",
        "{area} road e hatu pani, gari choltese na.",
    ],
    "ACCIDENT": [
        "Bus and CNG collision at the {area} junction; two people injured on the road.",
        "Motorbike accident near {area} flyover, rider is bleeding.",
    ],
    "MEDICAL": [
        "Elderly man collapsed on the footpath near {area}, not responding.",
        "Pregnant woman needs urgent transport to hospital from {area}.",
    ],
    "COLLAPSE": [
        "Part of an old building wall collapsed near {area}; debris on the road.",
    ],
    "ROADBLOCK": [
        "Large tree fell across the road near {area}; both lanes blocked.",
        "Construction material blocking one lane near {area}; traffic very slow.",
    ],
    "OTHER": [
        "Open manhole on the main road near {area}; dangerous at night.",
    ],
}

CATEGORY_WEIGHTS = {"FIRE": 5, "FLOOD": 6, "ACCIDENT": 6, "MEDICAL": 4, "COLLAPSE": 2, "ROADBLOCK": 4, "OTHER": 1}
ROAD_IMPACT_BY_CATEGORY = {
    "FIRE": ("NONE", "PARTIAL"), "FLOOD": ("PARTIAL", "BLOCKED"), "ACCIDENT": ("PARTIAL", "BLOCKED"),
    "MEDICAL": ("NONE",), "COLLAPSE": ("PARTIAL", "BLOCKED"), "ROADBLOCK": ("PARTIAL", "BLOCKED"),
    "OTHER": ("NONE", "PARTIAL"),
}
# How the 28 base reports end up: status -> count
STATUS_PLAN = ["SUBMITTED"] * 7 + ["VERIFIED"] * 5 + ["DISPATCHED"] * 5 + ["RESOLVED"] * 9 + ["REJECTED"] * 2

DEMO_PASSWORDS = {"DISPATCHER": "dispatch123", "CITIZEN": "citizen123", "RESPONDER": "responder123"}


def jitter(lat: float, lng: float, metres: float = 400) -> tuple[float, float]:
    d = metres / 111_320
    return round(lat + RNG.uniform(-d, d), 6), round(lng + RNG.uniform(-d, d), 6)


def make_users() -> list[User]:
    people = [
        ("Nusrat Jahan", "01711000001", "DISPATCHER"),
        ("Rahim Uddin", "01811000002", "CITIZEN"),
        ("Farhana Akter", "farhana@example.com", "CITIZEN"),
        ("Tanvir Hasan", "01911000004", "CITIZEN"),
        ("Karim Mollah", "01611000005", "RESPONDER"),
        ("Sumi Begum", "01511000006", "RESPONDER"),
    ]
    users = []
    for number, (name, contact, role) in enumerate(people, start=1):
        user = User(name, contact, role, id=f"USR-{number:04d}", created_at=to_iso(START - timedelta(days=30)))
        user.set_password(DEMO_PASSWORDS[role])
        users.append(user)
    return users


def make_units() -> list[ResponseUnit]:
    plan = [
        ("F-01", "FIRE_ENGINE", "Mirpur 10", "USR-0005"), ("F-02", "FIRE_ENGINE", "Tejgaon", None),
        ("F-03", "FIRE_ENGINE", "Motijheel", None), ("F-04", "FIRE_ENGINE", "Uttara Sector 7", None),
        ("A-01", "AMBULANCE", "Dhanmondi 27", "USR-0006"), ("A-02", "AMBULANCE", "Mohakhali", None),
        ("A-03", "AMBULANCE", "Shahbag", None), ("A-04", "AMBULANCE", "Badda", None),
        ("R-01", "RESCUE_SQUAD", "Farmgate", None), ("R-02", "RESCUE_SQUAD", "Jatrabari", None),
        ("V-01", "VOLUNTEER", "Mohammadpur", None), ("V-02", "VOLUNTEER", "Banani", None),
    ]
    units = []
    for number, (code, unit_type, area, user_id) in enumerate(plan, start=1):
        lat, lng = jitter(*AREAS[area], metres=200)
        units.append(ResponseUnit(code, unit_type, lat, lng, zone=area, user_id=user_id,
                                  contact=f"0170000{number:04d}", id=f"UNT-{number:04d}",
                                  created_at=to_iso(START - timedelta(days=30))))
    return units


def pick_unit(units: list[ResponseUnit], category: str) -> ResponseUnit | None:
    for unit in units:
        if unit.unit_type in UNITS_FOR[category] and unit.is_available:
            return unit
    return None


def build() -> dict[str, list]:
    users = make_users()
    units = make_units()
    citizens = [u.id for u in users if u.role == "CITIZEN"]
    dispatcher = "USR-0001"

    statuses = STATUS_PLAN[:]
    RNG.shuffle(statuses)
    categories = list(CATEGORY_WEIGHTS)
    weights = list(CATEGORY_WEIGHTS.values())

    reports: list[Report] = []
    incidents: list[Incident] = []

    def new_report(number, category, area, lat, lng, created, reporter):
        urgency = RNG.choice(("MEDIUM", "HIGH", "CRITICAL") if category in ("FIRE", "COLLAPSE", "MEDICAL")
                             else ("LOW", "MEDIUM", "HIGH"))
        return Report(
            category=category, reported_urgency=urgency,
            description=RNG.choice(DESCRIPTIONS[category]).format(area=area),
            lat=lat, lng=lng, road_impact=RNG.choice(ROAD_IMPACT_BY_CATEGORY[category]),
            reporter_id=reporter, device_id=None if reporter else f"device-{number:03d}",
            area=area, id=f"REP-{number:04d}", created_at=to_iso(created),
        )

    for number, status in enumerate(statuses, start=1):
        category = RNG.choices(categories, weights)[0]
        area = RNG.choice(list(AREAS))
        lat, lng = jitter(*AREAS[area])
        created = START + timedelta(hours=RNG.uniform(0, 7 * 24))
        reporter = RNG.choice(citizens + [None])          # None = guest report
        report = new_report(number, category, area, lat, lng, created, reporter)
        reports.append(report)

        if status == "SUBMITTED":
            continue
        verified = created + timedelta(minutes=RNG.uniform(3, 15))
        if status == "REJECTED":
            report.change_status("REJECTED", dispatcher, "duplicate or not an emergency", verified)
            continue

        report.change_status("VERIFIED", dispatcher, now=verified)
        report.set_priority(URGENCY_POINTS[report.reported_urgency], dispatcher, verified)
        incident = Incident(category, lat, lng, report_ids=[report.id], priority=report.priority,
                            id=f"INC-{len(incidents) + 1:04d}", created_at=report.created_at)
        incident.change_status("VERIFIED", verified)
        report.incident_id = incident.id
        incidents.append(incident)
        if status == "VERIFIED":
            continue

        unit = pick_unit(units, category)
        dispatched = verified + timedelta(minutes=RNG.uniform(2, 10))
        if unit is None:                                   # no free unit: stays verified
            continue
        unit.assign(incident.id)
        incident.assigned_unit_id = unit.id
        incident.change_status("DISPATCHED", dispatched)
        report.change_status("DISPATCHED", dispatcher, f"unit {unit.unit_code}", dispatched)
        if status == "DISPATCHED":
            continue

        resolved = dispatched + timedelta(minutes=RNG.uniform(30, 180))
        unit.arrive()
        unit.release()
        incident.change_status("RESOLVED", resolved)
        report.change_status("RESOLVED", unit.user_id or dispatcher, now=resolved)

    # Two duplicate reports of the first two open incidents, merged by the dispatcher.
    open_incidents = [inc for inc in incidents if inc.status in ("VERIFIED", "DISPATCHED")][:2]
    for incident in open_incidents:
        first = next(r for r in reports if r.id == incident.report_ids[0])
        lat, lng = jitter(first.lat, first.lng, metres=60)
        created = datetime.fromisoformat(first.created_at) + timedelta(minutes=RNG.uniform(2, 20))
        duplicate = new_report(len(reports) + 1, first.category, first.area, lat, lng, created,
                               RNG.choice(citizens))
        duplicate.change_status("VERIFIED", dispatcher, f"merged into {incident.id}",
                                created + timedelta(minutes=4))
        duplicate.set_priority(first.priority_score, dispatcher, created + timedelta(minutes=4))
        if incident.status == "DISPATCHED":
            duplicate.change_status("DISPATCHED", dispatcher, "joined dispatched incident",
                                    created + timedelta(minutes=5))
        duplicate.incident_id = incident.id
        incident.add_report(duplicate.id)
        incident.recompute_centroid([first.location, duplicate.location])
        reports.append(duplicate)

    return {
        "users": [u.to_dict() for u in users],
        "reports": [r.to_dict() for r in reports],
        "incidents": [i.to_dict() for i in incidents],
        "units": [u.to_dict() for u in units],
        "road_segments": [],
        "road_votes": [],
    }


def main() -> None:
    tables = build()
    for name, records in tables.items():
        path = save_json(SEED_DIR / f"{name}.json", records)
        print(f"{path.name:22} {len(records):3} records")


if __name__ == "__main__":
    main()
