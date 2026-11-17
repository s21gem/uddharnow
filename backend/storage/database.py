"""One SQLite connection shared by all repositories.

SQLite ships with Python (``sqlite3``), stores everything in one file and
needs no server, so the same code runs on a laptop and on the VPS.
"""

import sqlite3
import threading
from contextlib import contextmanager
from pathlib import Path

from core.exceptions import StorageError


class Database:
    """Opens the database file and runs SQL safely from several threads."""

    def __init__(self, path: str | Path):
        self.path = str(path)
        if self.path != ":memory:":
            Path(self.path).parent.mkdir(parents=True, exist_ok=True)
        try:
            self._conn = sqlite3.connect(self.path, check_same_thread=False)
        except sqlite3.Error as exc:
            raise StorageError(f"Cannot open database {self.path}: {exc}") from exc
        self._conn.row_factory = sqlite3.Row
        self._lock = threading.RLock()
        self._depth = 0
        self.execute("PRAGMA journal_mode=WAL")   # readers do not block the writer
        self.execute("PRAGMA synchronous=NORMAL")  # safe with WAL, far fewer disk flushes
        self.execute("PRAGMA foreign_keys=ON")

    @contextmanager
    def transaction(self):
        """Group statements: all are saved together, or none if an error occurs.

        Transactions can be nested; only the outermost one commits.
        """
        with self._lock:
            self._depth += 1
            try:
                yield self
                if self._depth == 1:
                    self._conn.commit()
            except BaseException:
                if self._depth == 1:
                    self._conn.rollback()
                raise
            finally:
                self._depth -= 1

    def execute(self, sql: str, params: tuple | list = ()) -> int:
        """Run one statement and return the number of rows it changed.

        ``sqlite3.IntegrityError`` is passed on so callers can report duplicates;
        any other database error becomes a ``StorageError``.
        """
        with self.transaction():
            try:
                return self._conn.execute(sql, params).rowcount
            except sqlite3.IntegrityError:
                raise
            except sqlite3.Error as exc:
                raise StorageError(f"Database error: {exc}") from exc

    def query(self, sql: str, params: tuple | list = ()) -> list[sqlite3.Row]:
        """Run a SELECT and return all rows."""
        with self._lock:
            try:
                return self._conn.execute(sql, params).fetchall()
            except sqlite3.Error as exc:
                raise StorageError(f"Database error: {exc}") from exc

    def close(self) -> None:
        with self._lock:
            self._conn.close()
