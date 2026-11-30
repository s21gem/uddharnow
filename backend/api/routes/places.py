from fastapi import APIRouter, Depends, Query

from api.deps import get_core
from core.app import UddharApp
from core.validators import validate_coords

router = APIRouter(prefix="/places", tags=["places"])

SERVICE_KINDS = {"hospital", "fire_station", "police"}


def place_out(place, metres: float | None = None) -> dict:
    data = place._asdict()
    if metres is not None:
        data["distance_m"] = round(metres, 1)
    return data


@router.get("/search", summary="Find areas, streets, hospitals and stations by name (public, offline)")
def search(q: str = Query(min_length=1, max_length=80), lat: float | None = None, lng: float | None = None,
           limit: int = Query(8, ge=1, le=20), core: UddharApp = Depends(get_core)):
    near = validate_coords(lat, lng) if lat is not None and lng is not None else None
    return [place_out(p) for p in core.places.search(q, limit, near)]


@router.get("/reverse", summary="Street and area name for a point (public)")
def reverse(lat: float, lng: float, core: UddharApp = Depends(get_core)):
    lat, lng = validate_coords(lat, lng)
    return {"label": core.describe_location(lat, lng), "lat": lat, "lng": lng}


@router.get("/services", summary="Hospitals, fire stations and police near a point (public)")
def services(lat: float, lng: float, radius_km: float = Query(3, gt=0, le=15), limit: int = Query(30, ge=1, le=100),
             core: UddharApp = Depends(get_core)):
    lat, lng = validate_coords(lat, lng)
    return [place_out(p, m) for p, m in core.places.nearest(lat, lng, SERVICE_KINDS, radius_km * 1000, limit)]
