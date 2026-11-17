"""Response units: roster management for dispatchers, mission steps for responders."""

from datetime import datetime

from core.constants import UNIT_STATUSES, UNIT_TYPES
from core.decorators import require_role
from core.events import EventBroker
from core.exceptions import DuplicateIdError, InvalidTransitionError, RecordNotFoundError, ValidationError
from core.managers.incident_manager import IncidentManager
from core.models import Incident, Report, ResponseUnit, User
from core.validators import validate_choice
from storage import Store


def unit_event(unit: ResponseUnit) -> dict:
    return {"id": unit.id, "unit_code": unit.unit_code, "status": unit.status,
            "on_duty": unit.on_duty, "lat": unit.lat, "lng": unit.lng,
            "current_incident_id": unit.current_incident_id}


class UnitManager:
    EDITABLE = ("zone", "contact", "unit_type", "user_id")

    def __init__(self, store: Store, broker: EventBroker, incidents: IncidentManager):
        self.store = store
        self.broker = broker
        self.incidents = incidents

    # ------------------------------------------------------------------
    # Dispatcher: roster
    # ------------------------------------------------------------------
    @require_role("DISPATCHER")
    def list_units(self, actor: User, unit_type: str | None = None, status: str | None = None) -> list[ResponseUnit]:
        filters = {}
        if unit_type:
            filters["unit_type"] = validate_choice(unit_type, UNIT_TYPES, "unit_type")
        if status:
            filters["status"] = validate_choice(status, UNIT_STATUSES, "status")
        units = self.store.units.find(**filters)
        units.sort(key=lambda u: u.unit_code)
        return units

    def _check_responder(self, user_id: str | None, unit_id: str | None = None) -> None:
        if not user_id:
            return
        user = self.store.users.get(user_id)
        if user.role != "RESPONDER":
            raise ValidationError("user_id", f"{user.id} is not a responder")
        for other in self.store.units.find(user_id=user_id):
            if other.id != unit_id:
                raise DuplicateIdError(f"{user.id} already leads unit {other.unit_code}")

    @require_role("DISPATCHER")
    def add_unit(self, actor: User, unit_code: str, unit_type: str, lat, lng, zone: str = "",
                 contact: str | None = None, user_id: str | None = None) -> ResponseUnit:
        unit = ResponseUnit(unit_code, unit_type, lat, lng, zone=zone, contact=contact, user_id=user_id)
        used_codes = {u.unit_code for u in self.store.units.all()}
        if unit.unit_code in used_codes:
            raise DuplicateIdError(f"Unit code {unit.unit_code} is already used")
        self._check_responder(user_id)
        self.store.units.add(unit)
        self.broker.publish("unit.updated", unit_event(unit))
        return unit

    @require_role("DISPATCHER")
    def update_unit(self, actor: User, unit_id: str, **changes) -> ResponseUnit:
        unit = self.store.units.get(unit_id)
        unknown = set(changes) - set(self.EDITABLE) - {"lat", "lng"}
        if unknown:
            raise ValidationError("fields", f"cannot change {', '.join(sorted(unknown))}")
        data = unit.to_dict()
        for field in self.EDITABLE:
            if field in changes:
                data[field] = changes[field] or None if field in ("contact", "user_id") else changes[field]
        if "lat" in changes or "lng" in changes:
            data["lat"], data["lng"] = changes.get("lat", unit.lat), changes.get("lng", unit.lng)
        if data["unit_type"] != unit.unit_type and unit.current_incident_id:
            raise InvalidTransitionError("Cannot change the type of a unit that is on a mission")
        updated = ResponseUnit.from_dict(data)            # re-validates every field
        self._check_responder(updated.user_id, unit.id)
        self.store.units.update(updated)
        self.broker.publish("unit.updated", unit_event(updated))
        return updated

    @require_role("DISPATCHER")
    def delete_unit(self, actor: User, unit_id: str) -> None:
        unit = self.store.units.get(unit_id)
        if unit.current_incident_id:
            raise InvalidTransitionError(f"Unit {unit.unit_code} is on a mission; recall it first")
        self.store.units.delete(unit_id)
        self.broker.publish("unit.deleted", {"id": unit_id})

    # ------------------------------------------------------------------
    # Responder: own unit and mission
    # ------------------------------------------------------------------
    @require_role("RESPONDER")
    def my_unit(self, actor: User) -> ResponseUnit:
        units = self.store.units.find(user_id=actor.id)
        if not units:
            raise RecordNotFoundError("No unit is linked to your account; ask the dispatcher")
        return units[0]

    @require_role("RESPONDER")
    def my_mission(self, actor: User) -> tuple[ResponseUnit, Incident | None, list[Report]]:
        unit = self.my_unit(actor)
        if not unit.current_incident_id:
            return unit, None, []
        incident = self.store.incidents.get(unit.current_incident_id)
        reports = [self.store.reports.get(rid) for rid in incident.report_ids]
        return unit, incident, reports

    @require_role("RESPONDER")
    def set_duty(self, actor: User, on_duty: bool) -> ResponseUnit:
        unit = self.my_unit(actor)
        unit.set_duty(on_duty)
        self.store.units.update(unit)
        self.broker.publish("unit.updated", unit_event(unit))
        return unit

    @require_role("RESPONDER")
    def arrived(self, actor: User) -> ResponseUnit:
        unit = self.my_unit(actor)
        unit.arrive()
        self.store.units.update(unit)
        self.broker.publish("unit.updated", unit_event(unit))
        return unit

    @require_role("RESPONDER")
    def complete_mission(self, actor: User, now: datetime | None = None) -> Incident:
        unit = self.my_unit(actor)
        if not unit.current_incident_id:
            raise InvalidTransitionError("You have no active mission")
        return self.incidents.resolve(actor, unit.current_incident_id, now)

    @require_role("RESPONDER")
    def move(self, actor: User, lat, lng) -> ResponseUnit:
        unit = self.my_unit(actor)
        unit.move_to(lat, lng)
        self.store.units.update(unit)
        self.broker.publish("unit.updated", unit_event(unit))
        return unit
