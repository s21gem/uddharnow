"""Request bodies. Pydantic only checks types here; the real rules are in
core/validators.py so the console and the API reject the same input."""

from pydantic import BaseModel, Field


class RegisterIn(BaseModel):
    name: str
    contact: str = Field(description="Bangladesh mobile (01XXXXXXXXX) or email")
    password: str


class StaffIn(RegisterIn):
    role: str = Field(description="DISPATCHER or RESPONDER")


class LoginIn(BaseModel):
    contact: str
    password: str


class ReasonIn(BaseModel):
    reason: str


class PriorityIn(BaseModel):
    priority: str


class MergeIn(BaseModel):
    incident_id: str


class AssignIn(BaseModel):
    unit_id: str


class UnitIn(BaseModel):
    unit_code: str
    unit_type: str
    lat: float
    lng: float
    zone: str = ""
    contact: str | None = None
    user_id: str | None = None


class UnitUpdateIn(BaseModel):
    zone: str | None = None
    contact: str | None = None
    unit_type: str | None = None
    user_id: str | None = None
    lat: float | None = None
    lng: float | None = None


class DutyIn(BaseModel):
    on_duty: bool


class LocationIn(BaseModel):
    lat: float
    lng: float


class VoteIn(BaseModel):
    vote: str = Field(description="CLEAR, PARTIAL or BLOCKED")


class RoadStatusIn(BaseModel):
    status: str


class RouteIn(BaseModel):
    from_lat: float
    from_lng: float
    to_lat: float
    to_lng: float
    mode: str = "CAR"
    alternatives: int = Field(2, ge=0, le=3, description="How many other routes to suggest")
    depart_at: str | None = Field(None, description="ISO time; traffic estimate uses its Dhaka hour")
