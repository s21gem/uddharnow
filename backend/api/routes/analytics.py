from fastapi import APIRouter, Depends
from fastapi.responses import FileResponse

from api.deps import current_user, dispatcher, get_core, optional_user
from core.app import UddharApp
from core.exceptions import AuthenticationError, PermissionDeniedError, RecordNotFoundError
from core.models import User
from core.paths import BACKUP_DIR, EXPORT_DIR

router = APIRouter(prefix="/analytics", tags=["analytics"])


@router.get("/summary", summary="Counts, percentages and response-time statistics")
def summary(user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return core.incidents.summary(user)


@router.get("/kpis", summary="Numbers for the dispatcher's top bar")
def kpis(user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return core.incidents.summary(user)["kpis"]


@router.get("/export/{table}.csv", summary="Download a table as CSV")
def export_csv(table: str, token: str | None = None, user: User | None = Depends(optional_user),
               core: UddharApp = Depends(get_core)):
    """Accepts the session token as ?token= too, so a browser link can download the file."""
    if user is None and token:
        user = core.auth.user_for_token(token)
    if user is None:
        raise AuthenticationError("Please log in")
    if user.role != "DISPATCHER":
        raise PermissionDeniedError("Dispatchers only")
    if table not in core.store.tables:
        raise RecordNotFoundError(f"No table named {table}")
    path = core.store.export_table_csv(table, EXPORT_DIR / f"{table}.csv")
    return FileResponse(path, media_type="text/csv", filename=f"uddharnow-{table}.csv")


@router.post("/backup", summary="Write a JSON backup of every table on the server")
def backup(user: User = Depends(dispatcher), core: UddharApp = Depends(get_core)):
    path = core.store.backup(BACKUP_DIR)
    return {"file": path.name, "counts": core.store.counts()}
