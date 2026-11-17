from fastapi import APIRouter, Depends, Request

from api.deps import get_core
from core import constants
from core.app import UddharApp
from core.places import DHAKA_AREAS

router = APIRouter(tags=["meta"])

API_VERSION = "0.4.0"


@router.get("/health", summary="Is the server up, and is the road graph loaded?")
def health(request: Request, core: UddharApp = Depends(get_core)):
    return {"status": "ok", "version": API_VERSION, "records": core.store.counts(),
            "road_graph": core.graph is not None,
            "road_nodes": core.graph.node_count if core.graph else 0,
            "live_clients": request.app.state.hub.client_count}


@router.get("/meta", summary="Fixed choices for app forms (categories, statuses, areas)")
def meta():
    return {
        "categories": constants.CATEGORIES,
        "urgency_levels": constants.URGENCY_LEVELS,
        "road_impacts": constants.ROAD_IMPACTS,
        "report_statuses": constants.REPORT_STATUSES,
        "unit_types": constants.UNIT_TYPES,
        "unit_statuses": constants.UNIT_STATUSES,
        "road_statuses": constants.ROAD_STATUSES,
        "travel_modes": constants.TRAVEL_MODES,
        "service_bbox": constants.SERVICE_BBOX,
        "areas": [{"name": name, "lat": lat, "lng": lng} for name, (lat, lng) in DHAKA_AREAS.items()],
        "limits": {"description_min": constants.DESCRIPTION_MIN, "description_max": constants.DESCRIPTION_MAX,
                   "photo_max_bytes": constants.PHOTO_MAX_BYTES, "password_min": constants.PASSWORD_MIN},
    }
