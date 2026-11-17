import pytest

from core.exceptions import StorageError
from simulator.replay import DEFAULT_SCENARIO, load_scenario, local_sender, run, scenario_events
from storage.json_io import save_json


def test_scenario_file_is_valid():
    scenario = load_scenario(DEFAULT_SCENARIO)
    assert len(scenario["events"]) >= 15


def test_generator_scales_waits():
    scenario = {"events": [{"at_s": 0}, {"at_s": 60}, {"at_s": 90}]}
    waits = [wait for wait, _, _ in scenario_events(scenario, speed=10)]
    assert waits == [0.0, 6.0, 3.0]
    assert [w for w, _, _ in scenario_events(scenario, speed=0)] == [0.0, 0.0, 0.0]


def test_replay_into_app_flags_duplicates(app):
    pauses = []
    summary = run(load_scenario(DEFAULT_SCENARIO), local_sender(app), speed=60, sleep=pauses.append, log=lambda _: None)
    assert summary["failed"] == 0 and summary["sent"] == 16
    assert sum(pauses) == pytest.approx(1020 / 60)
    fires = app.store.reports.find(category="FIRE", status="SUBMITTED")
    assert sum(1 for r in fires if r.duplicate_of_hint) == 2         # 2nd and 3rd New Market reports


def test_bad_scenario_rejected(tmp_path):
    path = tmp_path / "bad.json"
    save_json(path, {"events": [{"at_s": 0, "category": "VOLCANO"}]})
    with pytest.raises(StorageError):
        load_scenario(path)
