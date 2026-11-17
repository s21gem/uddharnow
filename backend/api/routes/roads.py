from fastapi import APIRouter, Depends

from api.deps import current_user, get_core
from api.schemas import RoadStatusIn, VoteIn
from api.serialize import segment_out, segments_geojson
from core.app import UddharApp
from core.models import User

router = APIRouter(prefix="/roads", tags=["roads"])


@router.get("", summary="Road segments as GeoJSON (public)")
def roads_geojson(status: str | None = None, core: UddharApp = Depends(get_core)):
    return segments_geojson(core.roads.list_segments(status))


@router.get("/list", summary="Road segments as plain records (public)")
def roads_list(status: str | None = None, core: UddharApp = Depends(get_core)):
    return [segment_out(s) for s in core.roads.list_segments(status)]


@router.get("/near", summary="Segments near a point, for the vote card (public)")
def roads_near(lat: float, lng: float, radius_m: float = 300, core: UddharApp = Depends(get_core)):
    radius_m = min(max(radius_m, 10), 2000)
    return [{"segment": segment_out(s), "distance_m": round(m, 1)} for s, m in core.roads.segments_near(lat, lng, radius_m)]


@router.post("/{segment_id}/vote")
def vote(segment_id: str, body: VoteIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return segment_out(core.roads.vote(user, segment_id, body.vote))


@router.post("/{segment_id}/override")
def override(segment_id: str, body: RoadStatusIn, user: User = Depends(current_user),
             core: UddharApp = Depends(get_core)):
    return segment_out(core.roads.override(user, segment_id, body.status))


@router.post("/{segment_id}/clear-override")
def clear_override(segment_id: str, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return segment_out(core.roads.clear_override(user, segment_id))


@router.post("/{segment_id}/reopen")
def reopen(segment_id: str, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return segment_out(core.roads.reopen(user, segment_id))
