from fastapi import APIRouter, Depends, File, Form, Header, UploadFile

from api.deps import current_user, get_core, optional_user
from api.images import save_photo
from api.schemas import MergeIn, ReasonIn
from api.serialize import incident_out, report_out
from core.app import UddharApp
from core.exceptions import UddharError
from core.models import User
from core.paths import DATA_DIR, UPLOAD_DIR

router = APIRouter(tags=["reports"])


def _store_photo(photo: UploadFile | None) -> str | None:
    if photo is None or not photo.filename:
        return None
    return save_photo(photo.file.read(), UPLOAD_DIR)


def _discard(path: str | None) -> None:
    if path:
        (DATA_DIR / path).unlink(missing_ok=True)


@router.post("/reports", status_code=201, summary="Submit a hazard report (login optional)")
def create_report(
    category: str = Form(), urgency: str = Form(), description: str = Form(),
    lat: float = Form(), lng: float = Form(), road_impact: str = Form("NONE"),
    area: str = Form(""), device_id: str | None = Form(None),
    photo: UploadFile | None = File(None),
    x_device_id: str | None = Header(None),
    user: User | None = Depends(optional_user), core: UddharApp = Depends(get_core),
):
    photo_path = _store_photo(photo)
    try:
        if not area.strip():  # name the place for the reporter, e.g. "Mirpur Road, Dhanmondi"
            try:
                area = core.describe_location(float(lat), float(lng))[:120]
            except UddharError:
                area = ""
        report = core.incidents.submit_report(user, category, urgency, description, lat, lng,
                                              road_impact=road_impact, area=area, photo_path=photo_path,
                                              device_id=device_id or x_device_id)
    except UddharError:
        _discard(photo_path)  # no orphan photos for rejected reports
        raise
    return report_out(report)


@router.get("/reports/mine", summary="The logged-in user's reports")
def my_reports(status: str | None = None, category: str | None = None, q: str | None = None,
               user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return [report_out(r) for r in core.incidents.my_reports(user, status, category, q)]


@router.get("/reports/{report_id}")
def get_report(report_id: str, user: User | None = Depends(optional_user), core: UddharApp = Depends(get_core)):
    report = core.incidents.get_report(user, report_id)
    reporter = None
    if user.role == "DISPATCHER" and report.reporter_id:
        reporter = core.store.users.get(report.reporter_id)
    return report_out(report, include_contact_of=reporter)


@router.post("/reports/{report_id}/followup", summary="Reporter adds a note or photo")
def followup(report_id: str, note: str = Form(), photo: UploadFile | None = File(None),
             user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    photo_path = _store_photo(photo)
    try:
        report = core.incidents.add_followup(user, report_id, note, photo_path)
    except UddharError:
        _discard(photo_path)
        raise
    return report_out(report)


@router.post("/reports/{report_id}/verify", summary="Dispatcher confirms a report; opens an incident")
def verify(report_id: str, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return incident_out(core.incidents.verify(user, report_id))


@router.post("/reports/{report_id}/reject")
def reject(report_id: str, body: ReasonIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return report_out(core.incidents.reject(user, report_id, body.reason))


@router.post("/reports/{report_id}/merge", summary="Attach a duplicate report to an incident")
def merge(report_id: str, body: MergeIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return incident_out(core.incidents.merge(user, report_id, body.incident_id))


@router.get("/feed", summary="Dispatcher live feed of reports")
def feed(status: str | None = None, category: str | None = None, q: str | None = None,
         duplicates_only: bool = False, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return [report_out(r) for r in core.incidents.feed(user, status, category, q, duplicates_only)]


@router.get("/alerts/nearby", summary="Verified open incidents near a point (public)")
def nearby(lat: float, lng: float, radius_km: float = 5, category: str | None = None,
           core: UddharApp = Depends(get_core)):
    return [{"incident": incident_out(i), "distance_m": round(m, 1)}
            for i, m in core.incidents.nearby_alerts(lat, lng, radius_km, category)]
