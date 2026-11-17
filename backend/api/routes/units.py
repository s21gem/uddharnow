from fastapi import APIRouter, Depends

from api.deps import current_user, get_core
from api.schemas import DutyIn, LocationIn, UnitIn, UnitUpdateIn
from api.serialize import incident_out, report_out, unit_out
from core.app import UddharApp
from core.models import User

router = APIRouter(prefix="/units", tags=["units"])


# ---- responder: own unit (declared before /{unit_id}) ----------------------
@router.get("/me", summary="Responder's own unit")
def my_unit(user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return unit_out(core.units.my_unit(user))


@router.get("/me/mission", summary="Responder's current mission, if any")
def my_mission(user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    unit, incident, reports = core.units.my_mission(user)
    return {"unit": unit_out(unit),
            "incident": incident_out(incident) if incident else None,
            "reports": [report_out(r) for r in reports]}


@router.post("/me/duty")
def set_duty(body: DutyIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return unit_out(core.units.set_duty(user, body.on_duty))


@router.post("/me/arrived")
def arrived(user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return unit_out(core.units.arrived(user))


@router.post("/me/complete", summary="Mission done: resolves the incident")
def complete(user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return incident_out(core.units.complete_mission(user))


@router.post("/me/location")
def move(body: LocationIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return unit_out(core.units.move(user, body.lat, body.lng))


# ---- dispatcher: roster ------------------------------------------------------
@router.get("")
def list_units(unit_type: str | None = None, status: str | None = None,
               user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return [unit_out(u) for u in core.units.list_units(user, unit_type, status)]


@router.post("", status_code=201)
def add_unit(body: UnitIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return unit_out(core.units.add_unit(user, body.unit_code, body.unit_type, body.lat, body.lng,
                                        body.zone, body.contact, body.user_id))


@router.put("/{unit_id}")
def update_unit(unit_id: str, body: UnitUpdateIn, user: User = Depends(current_user),
                core: UddharApp = Depends(get_core)):
    return unit_out(core.units.update_unit(user, unit_id, **body.model_dump(exclude_unset=True)))


@router.delete("/{unit_id}", status_code=204)
def delete_unit(unit_id: str, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    core.units.delete_unit(user, unit_id)
