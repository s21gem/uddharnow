"""The Store opens the database and holds one repository per entity.

It also owns the file operations that span every table: loading seed data,
JSON backup and restore, and CSV export.
"""

import logging
from datetime import datetime
from pathlib import Path

from core.exceptions import StorageError, UddharError
from core.models import Entity, Incident, Report, ResponseUnit, RoadSegment, RoadVote, User
from storage.csv_export import export_csv
from storage.database import Database
from storage.json_io import load_json, save_json
from storage.sqlite_repository import SqliteRepository

log = logging.getLogger(__name__)

BACKUP_VERSION = 1

# (table name, model class, columns indexed for filtering)
TABLES: tuple[tuple[str, type[Entity], tuple[str, ...]], ...] = (
    ("users", User, ("role", "contact")),
    ("reports", Report, ("status", "category", "reporter_id", "device_id", "incident_id", "grid_cell")),
    ("incidents", Incident, ("status", "category", "priority", "grid_cell")),
    ("units", ResponseUnit, ("status", "unit_type", "unit_code", "on_duty", "user_id", "grid_cell")),
    ("road_segments", RoadSegment, ("status", "linked_incident_id", "grid_cell")),
    ("road_votes", RoadVote, ("segment_id", "user_id")),
)

# Columns never written to CSV exports.
PRIVATE_FIELDS = {"password_hash", "salt", "failed_logins", "locked_until"}


class Store:
    def __init__(self, db_path: str | Path):
        self.db = Database(db_path)
        self.tables: dict[str, SqliteRepository] = {}
        with self.db.transaction():              # create all tables in one write
            for name, model, columns in TABLES:
                self.tables[name] = SqliteRepository(self.db, name, model, columns)
        # Named shortcuts, e.g. store.reports.get("REP-0001")
        self.users = self.tables["users"]
        self.reports = self.tables["reports"]
        self.incidents = self.tables["incidents"]
        self.units = self.tables["units"]
        self.road_segments = self.tables["road_segments"]
        self.road_votes = self.tables["road_votes"]

    # ------------------------------------------------------------------
    def counts(self) -> dict[str, int]:
        return {name: repo.count() for name, repo in self.tables.items()}

    def is_empty(self) -> bool:
        return sum(self.counts().values()) == 0

    def close(self) -> None:
        self.db.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc_info):
        self.close()

    # ------------------------------------------------------------------
    # Loading records from JSON (seed files and backups)
    # ------------------------------------------------------------------
    def _parse_records(self, table: str, raw) -> list[Entity]:
        """Turn a JSON list into model objects; every record is validated."""
        if not isinstance(raw, list):
            raise StorageError(f"{table}: expected a list of records")
        model = self.tables[table].model
        items, seen = [], set()
        for position, data in enumerate(raw, start=1):
            try:
                item = model.from_dict(data)
            except UddharError as exc:
                raise StorageError(f"{table} record {position}: {exc.message}") from None
            if item.id in seen:
                raise StorageError(f"{table}: ID {item.id} appears twice")
            seen.add(item.id)
            items.append(item)
        return items

    def _load_tables(self, raw_tables: dict[str, list]) -> dict[str, int]:
        """Validate everything first, then replace the tables in one transaction."""
        parsed = {name: self._parse_records(name, raw) for name, raw in raw_tables.items()}
        with self.db.transaction():
            for name, items in parsed.items():
                self.tables[name].replace_all(items)
        return {name: len(items) for name, items in parsed.items()}

    def load_seed(self, seed_dir: str | Path) -> dict[str, int]:
        """Fill the database from ``<seed_dir>/<table>.json`` files.

        A missing or damaged file loads as an empty table, with a warning.
        """
        seed_dir = Path(seed_dir)
        raw_tables = {}
        for name in self.tables:
            raw_tables[name] = load_json(seed_dir / f"{name}.json", default=[])
        return self._load_tables(raw_tables)

    # ------------------------------------------------------------------
    # Backup and restore
    # ------------------------------------------------------------------
    def backup(self, backup_dir: str | Path, now: datetime | None = None) -> Path:
        """Write every table to one timestamped JSON file and return its path."""
        moment = now or datetime.now()
        payload = {
            "version": BACKUP_VERSION,
            "created_at": moment.isoformat(timespec="seconds"),
            "tables": {name: [item.to_dict() for item in repo.all()] for name, repo in self.tables.items()},
        }
        path = Path(backup_dir) / f"backup-{moment:%Y%m%d-%H%M%S}.json"
        return save_json(path, payload)

    def restore(self, backup_file: str | Path) -> dict[str, int]:
        """Replace the database contents with a backup file.

        Nothing changes unless the whole file is valid.
        """
        payload = load_json(backup_file, default=None)
        if payload is None:
            raise StorageError(f"Backup {backup_file} is missing or unreadable")
        if not isinstance(payload, dict) or not isinstance(payload.get("tables"), dict):
            raise StorageError(f"{backup_file} is not an UddharNow backup")
        if payload.get("version") != BACKUP_VERSION:
            raise StorageError(f"Backup version {payload.get('version')} is not supported")
        raw_tables = {}
        for name, raw in payload["tables"].items():
            if name in self.tables:
                raw_tables[name] = raw
            else:
                log.warning("backup has unknown table %s; skipped", name)
        missing = [name for name in self.tables if name not in raw_tables]
        if missing:
            raise StorageError(f"Backup is missing tables: {', '.join(missing)}")
        return self._load_tables(raw_tables)

    # ------------------------------------------------------------------
    # CSV export
    # ------------------------------------------------------------------
    def export_table_csv(self, table: str, path: str | Path, items: list[Entity] | None = None) -> Path:
        """Export a table (or a filtered list of its records) to CSV, without private fields."""
        if table not in self.tables:
            raise StorageError(f"Unknown table {table}")
        repo = self.tables[table]
        rows = [item.to_dict() for item in (items if items is not None else repo.all())]
        columns = [field for field in repo.model.FIELDS if field not in PRIVATE_FIELDS]
        return export_csv(path, rows, columns)
