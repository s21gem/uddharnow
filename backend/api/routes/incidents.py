from fastapi import APIRouter, Depends

from api.deps import current_user, get_core
from api.schemas import AssignIn, PriorityIn
from api.serialize import incident_out, report_out, unit_out
from core.app import UddharApp
from core.models import User

router = APIRouter(prefix="/incidents", tags=["incidents"])


@router.get("", summary="Open incidents (or by status), most urgent first")
def list_incidents(status: str | None = None, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return [incident_out(i) for i in core.incidents.incidents(user, status)]


@router.get("/{incident_id}", summary="Incident with all its reports")
def get_incident(incident_id: str, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    incident, reports = core.incidents.get_incident(user, incident_id)
    return {**incident_out(incident), "reports": [report_out(r) for r in reports]}


@router.post("/{incident_id}/priority")
def set_priority(incident_id: str, body: PriorityIn, user: User = Depends(current_user),
                 core: UddharApp = Depends(get_core)):
    return incident_out(core.incidents.set_priority(user, incident_id, body.priority))


@router.get("/{incident_id}/nearest-units", summary="Available suitable units, nearest first")
def nearest_units(incident_id: str, limit: int = 5, user: User = Depends(current_user),
                  core: UddharApp = Depends(get_core)):
    return [{"unit": unit_out(u), "distance_m": round(m, 1)}
            for u, m in core.incidents.nearest_units(user, incident_id, min(max(limit, 1), 20))]


@router.post("/{incident_id}/assign")
def assign(incident_id: str, body: AssignIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return incident_out(core.incidents.assign(user, incident_id, body.unit_id))


@router.post("/{incident_id}/recall")
def recall(incident_id: str, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return incident_out(core.incidents.recall(user, incident_id))


@router.post("/{incident_id}/resolve")
def resolve(incident_id: str, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return incident_out(core.incidents.resolve(user, incident_id))
