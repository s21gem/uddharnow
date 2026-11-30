"""Place search and "where is this point?", using OSM places and street names. Works offline."""

import gzip
import json
from pathlib import Path
from typing import NamedTuple

from core.analytics import rank_by_distance
from core.exceptions import StorageError

# Approximate centres of well-known areas, used for quick picks in forms and the console.
DHAKA_AREAS = {
    "Mirpur 10": (23.8069, 90.3687),
    "Dhanmondi 27": (23.7561, 90.3740),
    "Gulshan 1": (23.7806, 90.4163),
    "Motijheel": (23.7330, 90.4172),
    "Farmgate": (23.7577, 90.3897),
    "Mohakhali": (23.7778, 90.4050),
    "Uttara Sector 7": (23.8728, 90.3984),
    "Badda": (23.7806, 90.4265),
    "Karwan Bazar": (23.7509, 90.3935),
    "Shahbag": (23.7383, 90.3958),
    "New Market": (23.7333, 90.3847),
    "Jatrabari": (23.7104, 90.4349),
    "Banani": (23.7937, 90.4066),
    "Mohammadpur": (23.7662, 90.3589),
    "Tejgaon": (23.7638, 90.3961),
}

# Higher number = shown first when two names match equally well.
KIND_RANK = {"area": 6, "suburb": 5, "neighbourhood": 4, "quarter": 4, "hospital": 4, "fire_station": 4,
             "station": 3, "aerodrome": 3, "bus_station": 3, "police": 3, "university": 3, "locality": 2,
             "street": 1}


class Place(NamedTuple):
    name: str
    kind: str  # area, suburb, hospital, fire_station, street, ...
    lat: float
    lng: float
    local_name: str | None = None


class PlaceIndex:
    def __init__(self, places: list[Place]):
        self.places = places
        # Lower-case search text for each place, computed once.
        self._text = [f"{p.name} {p.local_name or ''}".lower() for p in places]

    @classmethod
    def build(cls, places_file: str | Path | None = None, graph=None) -> "PlaceIndex":
        """Areas + OpenStreetMap places (if the file exists) + one point per named street in ``graph``."""
        places = [Place(name, "area", lat, lng) for name, (lat, lng) in DHAKA_AREAS.items()]
        if places_file and Path(places_file).exists():
            try:
                with gzip.open(places_file, "rt", encoding="utf-8") as handle:
                    for raw in json.load(handle)["places"]:
                        places.append(Place(raw["name"], raw["kind"], raw["lat"], raw["lng"], raw.get("local_name")))
            except (OSError, ValueError, KeyError) as exc:
                raise StorageError(f"Places file {places_file} is damaged: {exc}") from exc
        if graph is not None:
            seen: set[str] = set()
            for edge in graph.edges:
                if edge.name and edge.name not in seen and edge.length_m > 40:
                    seen.add(edge.name)
                    mid = edge.points[len(edge.points) // 2]
                    places.append(Place(edge.name, "street", mid[0], mid[1]))
        return cls(places)

    def search(self, query: str, limit: int = 8, near: tuple[float, float] | None = None) -> list[Place]:
        """Places whose name contains the query; names that start with it come first."""
        words = query.lower().split()
        if not words:
            return []
        scored = []
        for place, text in zip(self.places, self._text):
            if all(word in text for word in words):
                if text.startswith(words[0]):  # "hosp" -> "Hospital Road"
                    match = 3
                elif f" {words[0]}" in text:  # "hosp" -> "Square Hospital"
                    match = 2
                else:  # "spit" -> "Hospital"
                    match = 0
                scored.append((match + KIND_RANK.get(place.kind, 1) / 10, place))
        if near is not None and scored:  # among equally good names, nearer first
            ranked = dict(rank_by_distance(*near, [(p.lat, p.lng) for _, p in scored]))
            scored = [(score - ranked[i] / 1_000_000, p) for i, (score, p) in enumerate(scored)]
        scored.sort(key=lambda pair: -pair[0])
        return [place for _, place in scored[:limit]]

    def nearest(self, lat: float, lng: float, kinds: set[str] | None = None,
                max_m: float = 3000, limit: int = 1) -> list[tuple[Place, float]]:
        """Closest places (optionally of some kinds) within ``max_m``."""
        pool = [p for p in self.places if kinds is None or p.kind in kinds]
        ranked = rank_by_distance(lat, lng, [(p.lat, p.lng) for p in pool], limit=limit, max_m=max_m)
        return [(pool[i], metres) for i, metres in ranked]

    def describe(self, lat: float, lng: float, graph=None) -> str:
        """Human-friendly location, e.g. 'Kazi Nazrul Islam Avenue, Karwan Bazar'."""
        street = ""
        if graph is not None:
            snap = graph.snap(lat, lng, max_m=150)
            if snap is not None:
                street = graph.edges[snap.edge].name
        area = self.nearest(lat, lng, kinds={"area", "suburb", "neighbourhood", "quarter", "locality"}, max_m=2500)
        area_name = area[0][0].name if area else ""
        parts = [part for part in (street, area_name) if part]
        return ", ".join(dict.fromkeys(parts)) or f"{lat:.5f}, {lng:.5f}"
