"""Accounts and sessions."""

from datetime import datetime, timedelta

from core.constants import SESSION_HOURS
from core.exceptions import AuthenticationError, DuplicateIdError, PermissionDeniedError
from core.models import User, utc_now
from core.security import new_token
from core.validators import validate_choice, validate_contact
from core.constants import ROLES
from storage import Store


class AuthManager:
    def __init__(self, store: Store):
        self.store = store
        # token -> (user ID, expiry time). Sessions live in memory: a restart logs everyone out.
        self._sessions: dict[str, tuple[str, datetime]] = {}

    def _used_contacts(self) -> set[str]:
        return {user.contact for user in self.store.users.all()}

    def register(self, name: str, contact: str, password: str, role: str = "CITIZEN",
                 actor: User | None = None) -> User:
        """Create an account. Anyone can register as a citizen; only a dispatcher creates staff."""
        role = validate_choice(role, ROLES, "role")
        if role != "CITIZEN" and (actor is None or actor.role != "DISPATCHER"):
            raise PermissionDeniedError("Only a dispatcher can create dispatcher or responder accounts")
        user = User(name, contact, role)
        user.set_password(password)
        if user.contact in self._used_contacts():
            raise DuplicateIdError("An account with this contact already exists")
        return self.store.users.add(user)

    def login(self, contact: str, password: str, now: datetime | None = None) -> tuple[str, User]:
        """Check the password and return (session token, user)."""
        now = now or utc_now()
        matches = self.store.users.find(contact=validate_contact(contact))
        if not matches:
            raise AuthenticationError("Wrong contact or password")
        user = matches[0]
        if user.is_locked(now):
            raise AuthenticationError("Account locked for a few minutes after too many wrong passwords")
        if not user.check_password(password):
            user.record_failed_login(now)
            self.store.users.update(user)
            raise AuthenticationError("Wrong contact or password")
        user.reset_failed_logins()
        self.store.users.update(user)
        token = new_token()
        self._sessions[token] = (user.id, now + timedelta(hours=SESSION_HOURS))
        return token, user

    def list_users(self, actor: User, role: str | None = None) -> list[User]:
        """Dispatchers can list accounts, e.g. responders to link to a unit."""
        if actor.role != "DISPATCHER":
            raise PermissionDeniedError("Only a dispatcher can list accounts")
        if role:
            return self.store.users.find(role=validate_choice(role, ROLES, "role"))
        return self.store.users.all()

    def logout(self, token: str) -> None:
        self._sessions.pop(token, None)

    def user_for_token(self, token: str, now: datetime | None = None) -> User:
        session = self._sessions.get(token)
        if session is None:
            raise AuthenticationError("Please log in")
        user_id, expires = session
        if (now or utc_now()) >= expires:
            self._sessions.pop(token, None)
            raise AuthenticationError("Session expired, please log in again")
        return self.store.users.get(user_id)
