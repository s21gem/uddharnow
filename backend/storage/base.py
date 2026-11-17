"""The Repository interface.

Managers talk only to this interface, never to SQLite or files directly.
The midterm uses ``SqliteRepository``; the final term adds a PostgreSQL
version that passes the same tests.
"""

from abc import ABC, abstractmethod
from typing import Generic, TypeVar

from core.models import Entity

T = TypeVar("T", bound=Entity)


class Repository(ABC, Generic[T]):
    """Create, read, update and delete records of one entity type."""

    @abstractmethod
    def add(self, item: T) -> T:
        """Save a new record. Gives it an ID if it has none. Raises DuplicateIdError."""

    @abstractmethod
    def get(self, item_id: str) -> T:
        """Return one record. Raises RecordNotFoundError."""

    @abstractmethod
    def update(self, item: T) -> T:
        """Save changes to an existing record. Raises RecordNotFoundError."""

    @abstractmethod
    def delete(self, item_id: str) -> None:
        """Remove a record. Raises RecordNotFoundError."""

    @abstractmethod
    def all(self) -> list[T]:
        """Every record, oldest first."""

    @abstractmethod
    def find(self, **filters) -> list[T]:
        """Records whose indexed fields equal the given values (a list means 'any of')."""

    @abstractmethod
    def count(self, **filters) -> int:
        """Number of records matching the filters."""

    @abstractmethod
    def replace_all(self, items: list[T]) -> None:
        """Delete everything and save these records instead (used by restore)."""

    def exists(self, item_id: str) -> bool:
        return self.count(id=item_id) > 0
