"""Builds the whole application object: storage, event broker, managers, router.

The console and the API both start from ``UddharApp``, so they share exactly
the same rules.
"""

import logging
from pathlib import Path

from core.events import EventBroker
from core.exceptions import StorageError
from core.managers import AuthManager, IncidentManager, RoadManager, UnitManager
from core.paths import DB_PATH, GRAPH_DIR, SEED_DIR
from core.routing import RoadGraph, SafeRouter
from core.triage import get_engine
from storage import Store

log = logging.getLogger(__name__)

GRAPH_FILE = GRAPH_DIR / "dhaka_drive.json.gz"


class UddharApp:
    def __init__(self, db_path: str | Path = DB_PATH, triage_engine: str = "rule",
                 seed_dir: str | Path | None = SEED_DIR, load_graph: bool = False,
                 graph: RoadGraph | None = None):
        self.store = Store(db_path)
        if seed_dir is not None and self.store.is_empty():
            self.store.load_seed(seed_dir)

        self.graph = graph
        if self.graph is None and load_graph:
            try:
                self.graph = RoadGraph.load(GRAPH_FILE)
            except StorageError as exc:          # the app still works, only routing is off
                log.warning("%s", exc.message)
        self.router = SafeRouter(self.graph) if self.graph else None

        self.broker = EventBroker()
        self.auth = AuthManager(self.store)
        self.incidents = IncidentManager(self.store, get_engine(triage_engine), self.broker)
        self.units = UnitManager(self.store, self.broker, self.incidents)
        self.roads = RoadManager(self.store, self.broker,
                                 segment_factory=self.graph.segment_at if self.graph else None)

    def close(self) -> None:
        self.store.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc_info):
        self.close()
