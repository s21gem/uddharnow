"""Replay a scenario file as a stream of citizen reports.

Run against a live server (what the audience sees in the app):
    python -m simulator.replay --api http://localhost:8000 --speed 10

Or straight into the local database without a server:
    python -m simulator.replay --local --speed 0

``scenario_events`` is a generator: it reads one event at a time and yields
how long to wait before it, so a long scenario never has to sit in memory as
a fully prepared list, and the timing logic stays separate from sending.
"""

import argparse
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Callable, Iterator

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from core.constants import CATEGORIES, ROAD_IMPACTS, URGENCY_LEVELS  # noqa: E402
from core.exceptions import StorageError, UddharError  # noqa: E402
from core.paths import DATA_DIR  # noqa: E402
from storage.json_io import load_json  # noqa: E402

DEFAULT_SCENARIO = Path(__file__).resolve().parents[1] / "data" / "scenarios" / "dhaka_monsoon_evening.json"
REQUIRED = ("at_s", "category", "urgency", "road_impact", "lat", "lng", "description")


def load_scenario(path: str | Path) -> dict:
    """Read and check a scenario file. Events are sorted by their start time."""
    data = load_json(path, default=None)
    if not isinstance(data, dict) or not isinstance(data.get("events"), list) or not data["events"]:
        raise StorageError(f"{path} is not a scenario file with an 'events' list")
    for number, event in enumerate(data["events"], start=1):
        missing = [key for key in REQUIRED if key not in event]
        if missing:
            raise StorageError(f"event {number} is missing {', '.join(missing)}")
        if event["category"] not in CATEGORIES or event["urgency"] not in URGENCY_LEVELS \
                or event["road_impact"] not in ROAD_IMPACTS:
            raise StorageError(f"event {number} has an unknown category, urgency or road impact")
    data["events"].sort(key=lambda e: e["at_s"])
    return data


def scenario_events(scenario: dict, speed: float = 1.0) -> Iterator[tuple[float, int, dict]]:
    """Yield (seconds to wait, event number, event). speed 10 = ten times faster; 0 = no waiting."""
    previous = 0.0
    for number, event in enumerate(scenario["events"], start=1):
        gap = max(0.0, event["at_s"] - previous)
        previous = event["at_s"]
        yield (gap / speed if speed > 0 else 0.0), number, event


Sender = Callable[[int, dict], str]       # returns the new report ID


def api_sender(base_url: str) -> Sender:
    """Send each event as a guest report to a running server (needs httpx)."""
    import httpx

    client = httpx.Client(base_url=base_url.rstrip("/") + "/api/v1", timeout=10)

    def send(number: int, event: dict) -> str:
        response = client.post("/reports", headers={"X-Device-Id": f"replay-{number:03d}"}, data={
            "category": event["category"], "urgency": event["urgency"], "road_impact": event["road_impact"],
            "description": event["description"], "lat": str(event["lat"]), "lng": str(event["lng"]),
            "area": event.get("area", ""),
        })
        if response.status_code != 201:
            raise UddharError(response.json().get("error", {}).get("message", response.text))
        return response.json()["id"]

    return send


def local_sender(app) -> Sender:
    """Submit each event straight through the core (no server needed)."""
    def send(number: int, event: dict) -> str:
        report = app.incidents.submit_report(None, event["category"], event["urgency"], event["description"],
                                             event["lat"], event["lng"], road_impact=event["road_impact"],
                                             area=event.get("area", ""), device_id=f"replay-{number:03d}")
        return report.id
    return send


def run(scenario: dict, send: Sender, speed: float = 1.0, sleep=time.sleep, log=print) -> dict:
    """Play the scenario. A failed event is reported and skipped; the replay continues."""
    sent, failed = [], 0
    for wait, number, event in scenario_events(scenario, speed):
        if wait:
            sleep(wait)
        try:
            report_id = send(number, event)
            sent.append(event["category"])
            log(f"[{event['at_s']:>5}s] {report_id} {event['category']:9} {event.get('area', '')}")
        except UddharError as exc:
            failed += 1
            log(f"[{event['at_s']:>5}s] event {number} failed: {exc.message}")
    return {"sent": len(sent), "failed": failed, "by_category": dict(Counter(sent))}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--scenario", default=str(DEFAULT_SCENARIO))
    parser.add_argument("--speed", type=float, default=10.0, help="10 = ten times real time, 0 = all at once")
    target = parser.add_mutually_exclusive_group()
    target.add_argument("--api", default="http://localhost:8000", help="server address")
    target.add_argument("--local", action="store_true", help=f"write into {DATA_DIR / 'uddharnow.db'} directly")
    args = parser.parse_args(argv)

    try:
        scenario = load_scenario(args.scenario)
    except StorageError as exc:
        print(f"Cannot load scenario: {exc.message}")
        return 1
    print(f"Replaying '{scenario['name']}' ({len(scenario['events'])} events) at speed {args.speed}")
    if args.local:
        from core.app import UddharApp
        with UddharApp(load_graph=True) as app:
            summary = run(scenario, local_sender(app), args.speed)
    else:
        summary = run(scenario, api_sender(args.api), args.speed)
    print(f"Done: {summary}")
    return 0 if summary["failed"] == 0 else 2


if __name__ == "__main__":
    sys.exit(main())
