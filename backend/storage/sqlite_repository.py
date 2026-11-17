"""Repository that keeps one entity type in one SQLite table.

Each table has:
- ``id``          primary key, e.g. REP-0001
- ``created_at``  for ordering
- index columns   copied from the object so SQL can filter on them
- ``data``        the full record as JSON

So filtering is fast, while adding a field to a model needs no table change.
"""

import json
import re
import sqlite3

from core.exceptions import DuplicateIdError, RecordNotFoundError, StorageError, ValidationError
from core.models import Entity
from storage.base import Repository
from storage.database import Database

_IDENTIFIER = re.compile(r"^[a-z_][a-z0-9_]*$")


def _check_identifier(name: str) -> str:
    """Table and column names cannot be SQL parameters, so only allow safe names."""
    if not _IDENTIFIER.match(name):
        raise ValueError(f"unsafe SQL identifier: {name!r}")
    return name


class SqliteRepository(Repository):
    def __init__(self, db: Database, table: str, model: type[Entity], index_columns: tuple[str, ...] = ()):
        self.db = db
        self.table = _check_identifier(table)
        self.model = model
        self.index_columns = tuple(_check_identifier(col) for col in index_columns)
        self._create_table()

    # ------------------------------------------------------------------
    # Schema
    # ------------------------------------------------------------------
    def _create_table(self) -> None:
        columns = "".join(f", {col}" for col in self.index_columns)
        self.db.execute(
            f"CREATE TABLE IF NOT EXISTS {self.table} "
            f"(id TEXT PRIMARY KEY, created_at TEXT NOT NULL{columns}, data TEXT NOT NULL)"
        )
        self._add_missing_columns()
        for col in ("created_at", *self.index_columns):
            self.db.execute(f"CREATE INDEX IF NOT EXISTS idx_{self.table}_{col} ON {self.table} ({col})")

    def _add_missing_columns(self) -> None:
        """If a newer version indexes more columns, add them and fill them from the stored data."""
        existing = {row["name"] for row in self.db.query(f"PRAGMA table_info({self.table})")}
        missing = [col for col in self.index_columns if col not in existing]
        if not missing:
            return
        with self.db.transaction():
            for col in missing:
                self.db.execute(f"ALTER TABLE {self.table} ADD COLUMN {col}")
            for item in self.all():
                self.update(item)

    # ------------------------------------------------------------------
    # Conversion between objects and rows
    # ------------------------------------------------------------------
    def _row_values(self, item: Entity) -> list:
        values = [item.id, item.created_at]
        values += [getattr(item, col) for col in self.index_columns]
        values.append(json.dumps(item.to_dict(), ensure_ascii=False))
        return values

    def _from_row(self, row: sqlite3.Row) -> Entity:
        try:
            return self.model.from_dict(json.loads(row["data"]))
        except (json.JSONDecodeError, ValidationError) as exc:
            raise StorageError(f"Record {row['id']} in {self.table} is damaged: {exc}") from exc

    # ------------------------------------------------------------------
    # IDs
    # ------------------------------------------------------------------
    def next_id(self) -> str:
        """Next ID in sequence, e.g. REP-0031 after REP-0030."""
        prefix = self.model.PREFIX
        rows = self.db.query(f"SELECT id FROM {self.table} WHERE id LIKE ?", (f"{prefix}-%",))
        numbers = set()
        for row in rows:
            tail = row["id"][len(prefix) + 1:]
            if tail.isdigit():
                numbers.add(int(tail))
        return f"{prefix}-{(max(numbers) + 1 if numbers else 1):04d}"

    # ------------------------------------------------------------------
    # CRUD
    # ------------------------------------------------------------------
    def add(self, item: Entity) -> Entity:
        placeholders = ", ".join("?" for _ in range(len(self.index_columns) + 3))
        with self.db.transaction():
            if not item.id:
                item.id = self.next_id()
            try:
                self.db.execute(f"INSERT INTO {self.table} VALUES ({placeholders})", self._row_values(item))
            except sqlite3.IntegrityError:
                raise DuplicateIdError(f"{self.table}: ID {item.id} already exists") from None
        return item

    def get(self, item_id: str) -> Entity:
        rows = self.db.query(f"SELECT * FROM {self.table} WHERE id = ?", (item_id,))
        if not rows:
            raise RecordNotFoundError(f"{self.table}: no record with ID {item_id}")
        return self._from_row(rows[0])

    def update(self, item: Entity) -> Entity:
        assignments = ", ".join(f"{col} = ?" for col in ("id", "created_at", *self.index_columns, "data"))
        changed = self.db.execute(
            f"UPDATE {self.table} SET {assignments} WHERE id = ?", [*self._row_values(item), item.id]
        )
        if changed == 0:
            raise RecordNotFoundError(f"{self.table}: no record with ID {item.id}")
        return item

    def delete(self, item_id: str) -> None:
        if self.db.execute(f"DELETE FROM {self.table} WHERE id = ?", (item_id,)) == 0:
            raise RecordNotFoundError(f"{self.table}: no record with ID {item_id}")

    def all(self) -> list[Entity]:
        rows = self.db.query(f"SELECT * FROM {self.table} ORDER BY created_at, id")
        return [self._from_row(row) for row in rows]

    # ------------------------------------------------------------------
    # Filtering
    # ------------------------------------------------------------------
    def _where(self, filters: dict) -> tuple[str, list]:
        """Build a WHERE clause from keyword filters on indexed columns only."""
        allowed = {"id", *self.index_columns}
        clauses, params = [], []
        for col, value in filters.items():
            if col not in allowed:
                raise ValueError(f"{self.table}: cannot filter on {col!r}; indexed columns are {sorted(allowed)}")
            if value is None:
                clauses.append(f"{col} IS NULL")
            elif isinstance(value, (list, tuple, set, frozenset)):
                values = list(value)
                if not values:
                    clauses.append("0")          # 'any of nothing' matches nothing
                else:
                    clauses.append(f"{col} IN ({', '.join('?' for _ in values)})")
                    params.extend(values)
            else:
                clauses.append(f"{col} = ?")
                params.append(value)
        return (" WHERE " + " AND ".join(clauses)) if clauses else "", params

    def find(self, **filters) -> list[Entity]:
        where, params = self._where(filters)
        rows = self.db.query(f"SELECT * FROM {self.table}{where} ORDER BY created_at, id", params)
        return [self._from_row(row) for row in rows]

    def count(self, **filters) -> int:
        where, params = self._where(filters)
        return self.db.query(f"SELECT COUNT(*) AS n FROM {self.table}{where}", params)[0]["n"]

    def replace_all(self, items: list[Entity]) -> None:
        with self.db.transaction():
            self.db.execute(f"DELETE FROM {self.table}")
            for item in items:
                self.add(item)
