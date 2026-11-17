"""Shared FastAPI dependencies: the app object and the logged-in user."""

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from core.app import UddharApp
from core.exceptions import AuthenticationError, PermissionDeniedError
from core.models import User

bearer = HTTPBearer(auto_error=False)


def get_core(request: Request) -> UddharApp:
    return request.app.state.core


def optional_user(credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
                  core: UddharApp = Depends(get_core)) -> User | None:
    """The user for a Bearer token, or None when no token is sent (guest)."""
    if credentials is None:
        return None
    return core.auth.user_for_token(credentials.credentials)


def current_user(user: User | None = Depends(optional_user)) -> User:
    if user is None:
        raise AuthenticationError("Please log in")
    return user


def dispatcher(user: User = Depends(current_user)) -> User:
    """For endpoints that touch storage directly (export, backup) rather than a manager."""
    if user.role != "DISPATCHER":
        raise PermissionDeniedError("Dispatchers only")
    return user
