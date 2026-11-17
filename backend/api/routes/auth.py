from fastapi import APIRouter, Depends
from fastapi.security import HTTPAuthorizationCredentials

from api.deps import bearer, current_user, get_core
from api.schemas import LoginIn, RegisterIn, StaffIn
from core.app import UddharApp
from core.models import User

router = APIRouter(prefix="/auth", tags=["accounts"])


@router.post("/register", status_code=201, summary="Create a citizen account and log in")
def register(body: RegisterIn, core: UddharApp = Depends(get_core)):
    core.auth.register(body.name, body.contact, body.password)
    token, user = core.auth.login(body.contact, body.password)
    return {"token": token, "user": user.public_dict()}


@router.post("/login", summary="Log in and get a session token")
def login(body: LoginIn, core: UddharApp = Depends(get_core)):
    token, user = core.auth.login(body.contact, body.password)
    return {"token": token, "user": user.public_dict()}


@router.post("/logout", status_code=204)
def logout(credentials: HTTPAuthorizationCredentials | None = Depends(bearer), core: UddharApp = Depends(get_core)):
    if credentials:
        core.auth.logout(credentials.credentials)


@router.get("/me")
def me(user: User = Depends(current_user)):
    return user.public_dict()


@router.post("/staff", status_code=201, summary="Dispatcher creates a dispatcher or responder account")
def create_staff(body: StaffIn, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return core.auth.register(body.name, body.contact, body.password, body.role, actor=user).public_dict()


@router.get("/users", summary="Dispatcher lists accounts, optionally by role")
def list_users(role: str | None = None, user: User = Depends(current_user), core: UddharApp = Depends(get_core)):
    return [u.public_dict() for u in core.auth.list_users(user, role)]
