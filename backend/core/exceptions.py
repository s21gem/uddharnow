"""Custom exceptions.

Every error the user can cause is an ``UddharError``. The console prints its
message and returns to the menu; the API turns it into a JSON error with the
matching HTTP status.
"""


class UddharError(Exception):
    """Base class for all expected UddharNow errors."""

    code = "UDDHAR_ERROR"
    http_status = 400

    def __init__(self, message: str):
        super().__init__(message)
        self.message = message

    def to_dict(self) -> dict:
        return {"code": self.code, "message": self.message}


class ValidationError(UddharError):
    """Input has the wrong type, is empty, too long, or out of range."""

    code = "VALIDATION_ERROR"
    http_status = 422

    def __init__(self, field: str, message: str):
        super().__init__(f"{field}: {message}")
        self.field = field


class DuplicateIdError(UddharError):
    code = "DUPLICATE_ID"
    http_status = 409


class RecordNotFoundError(UddharError):
    code = "RECORD_NOT_FOUND"
    http_status = 404


class InvalidTransitionError(UddharError):
    """A status change that the rules do not allow, e.g. RESOLVED -> SUBMITTED."""

    code = "INVALID_TRANSITION"
    http_status = 409


class AuthenticationError(UddharError):
    code = "AUTHENTICATION_FAILED"
    http_status = 401


class PermissionDeniedError(UddharError):
    code = "PERMISSION_DENIED"
    http_status = 403


class StorageError(UddharError):
    """A database or file problem the program recovered from or reported."""

    code = "STORAGE_ERROR"
    http_status = 500


class NoRouteError(UddharError):
    code = "NO_ROUTE"
    http_status = 404
