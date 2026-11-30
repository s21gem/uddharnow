"""UddharApp puts storage, managers and maps together. The console and the API both use it."""

import logging
from pathlib import Path

from core.events import EventBroker
from core.exceptions import StorageError
from core.managers import AuthManager, IncidentManager, RoadManager, UnitManager
from core.paths import DB_PATH, GRAPH_DIR, SEED_DIR
from core.places import PlaceIndex
from core.routing import RoadGraph, SafeRouter
from core.triage import get_engine
from storage import Store

log = logging.getLogger(__name__)

GRAPH_FILE = GRAPH_DIR / "dhaka_drive.json.gz"  # cars and buses
WALK_GRAPH_FILE = GRAPH_DIR / "dhaka_all.json.gz"  # walking and rickshaws (lanes, footpaths)
PLACES_FILE = GRAPH_DIR / "dhaka_places.json.gz"


def _load(path: Path, name: str) -> RoadGraph | None:
    try:
        return RoadGraph.load(path, name)
    except StorageError as exc:  # the app still works, only routing is limited
        log.warning("%s", exc.message)
        return None


class UddharApp:
    def __init__(self, db_path: str | Path = DB_PATH, triage_engine: str = "rule",
                 seed_dir: str | Path | None = SEED_DIR, load_graph: bool = False,
                 graph: RoadGraph | None = None, walk_graph: RoadGraph | None = None):
        self.store = Store(db_path)
        if seed_dir is not None and self.store.is_empty():
            self.store.load_seed(seed_dir)

        self.graph = graph
        self.walk_graph = walk_graph
        if load_graph:
            self.graph = self.graph or _load(GRAPH_FILE, "drive")
            self.walk_graph = self.walk_graph or _load(WALK_GRAPH_FILE, "all")
        self.router = SafeRouter(self.graph, self.walk_graph) if self.graph else None
        self.places = PlaceIndex.build(PLACES_FILE if load_graph else None, self.graph)

        self.broker = EventBroker()
        self.auth = AuthManager(self.store)
        self.incidents = IncidentManager(self.store, get_engine(triage_engine), self.broker)
        self.units = UnitManager(self.store, self.broker, self.incidents)
        self.roads = RoadManager(self.store, self.broker,
                                 segment_factory=self.graph.segment_at if self.graph else None)

    def describe_location(self, lat: float, lng: float) -> str:
        return self.places.describe(lat, lng, self.graph)

    def close(self) -> None:
        self.store.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc_info):
        self.close()
