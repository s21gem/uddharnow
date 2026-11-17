import json

import pytest

from core.exceptions import DuplicateIdError, RecordNotFoundError, StorageError
from core.geo import cells_around
from core.models import Report
from core.paths import SEED_DIR
from storage import Store
from storage.json_io import backup_path, load_json, save_json

from conftest import LAT, LNG


# ---------------------------------------------------------------- repository
def test_add_assigns_sequential_ids(store, report):
    first = store.reports.add(report)
    second = store.reports.add(Report("FLOOD", "LOW", "Water on the main road here", LAT, LNG))
    assert (first.id, second.id) == ("REP-0001", "REP-0002")


def test_get_returns_equal_object(store, report):
    store.reports.add(report)
    assert store.reports.get(report.id) == report


def test_duplicate_id_rejected(store, report):
    store.reports.add(report)
    clone = Report.from_dict(report.to_dict())
    with pytest.raises(DuplicateIdError):
        store.reports.add(clone)


def test_missing_records(store):
    with pytest.raises(RecordNotFoundError):
        store.reports.get("REP-9999")
    with pytest.raises(RecordNotFoundError):
        store.reports.delete("REP-9999")
    with pytest.raises(RecordNotFoundError):
        store.reports.update(Report("FIRE", "LOW", "Not saved anywhere yet", LAT, LNG, id="REP-9999"))


def test_update_and_find(store, report):
    store.reports.add(report)
    report.change_status("VERIFIED", "USR-0001")
    store.reports.update(report)
    assert [r.id for r in store.reports.find(status="VERIFIED")] == [report.id]
    assert store.reports.find(status=["SUBMITTED"]) == []
    assert store.reports.count(status=("VERIFIED", "SUBMITTED")) == 1
    assert store.reports.find(status=[]) == []


def test_find_rejects_unindexed_column(store):
    with pytest.raises(ValueError):
        store.reports.find(description="x")


def test_grid_lookup(store, report):
    store.reports.add(report)
    assert store.reports.find(grid_cell=cells_around(LAT, LNG, 300)) == [report]


def test_delete(store, report):
    store.reports.add(report)
    store.reports.delete(report.id)
    assert store.reports.count() == 0


def test_data_survives_reopen(tmp_path, report):
    with Store(tmp_path / "x.db") as s:
        s.reports.add(report)
    with Store(tmp_path / "x.db") as s:
        assert s.reports.get(report.id) == report


def test_failed_transaction_changes_nothing(store, report):
    with pytest.raises(RuntimeError):
        with store.db.transaction():
            store.reports.add(report)
            raise RuntimeError("crash in the middle")
    assert store.reports.count() == 0


# ---------------------------------------------------------------- JSON files
def test_save_json_keeps_backup(tmp_path):
    path = tmp_path / "a.json"
    save_json(path, [1])
    save_json(path, [2])
    assert load_json(path) == [2]
    assert json.loads(backup_path(path).read_text(encoding="utf-8")) == [1]


def test_load_json_missing_and_empty(tmp_path):
    assert load_json(tmp_path / "none.json", default=[]) == []
    (tmp_path / "empty.json").write_text("   ", encoding="utf-8")
    assert load_json(tmp_path / "empty.json", default=[]) == []


def test_load_json_falls_back_to_bak(tmp_path):
    path = tmp_path / "a.json"
    save_json(path, ["good"])
    save_json(path, ["newer"])
    path.write_text("{broken", encoding="utf-8")
    assert load_json(path, default=[]) == ["good"]


# ---------------------------------------------------------------- seed, backup, restore
def test_seed_loads_and_is_valid(store):
    counts = store.load_seed(SEED_DIR)
    assert counts["reports"] >= 30 and counts["units"] == 12 and counts["users"] == 6
    for incident in store.incidents.all():
        for report_id in incident.report_ids:
            assert store.reports.get(report_id).incident_id == incident.id


def test_backup_and_restore_round_trip(store, tmp_path):
    store.load_seed(SEED_DIR)
    before = {name: [i.to_dict() for i in repo.all()] for name, repo in store.tables.items()}
    path = store.backup(tmp_path / "backups")
    store.reports.delete("REP-0001")
    store.restore(path)
    after = {name: [i.to_dict() for i in repo.all()] for name, repo in store.tables.items()}
    assert after == before


def test_restore_rejects_bad_file_and_keeps_data(store, tmp_path):
    store.load_seed(SEED_DIR)
    count = store.reports.count()
    bad = tmp_path / "bad.json"
    save_json(bad, {"version": 1, "tables": {"reports": [{"category": "FIRE"}]}})
    with pytest.raises(StorageError):
        store.restore(bad)
    assert store.reports.count() == count


def test_csv_export_hides_passwords(store, tmp_path):
    store.load_seed(SEED_DIR)
    path = store.export_table_csv("users", tmp_path / "users.csv")
    text = path.read_text(encoding="utf-8-sig")
    assert "password_hash" not in text and "salt" not in text
    assert text.count("\n") == 7                      # header + 6 users
