"""Password hashing and session tokens with the standard library only.

A stored hash looks like ``pbkdf2_sha256$200000$<hex digest>``: the round
count is kept with the hash, so it can be raised later without breaking
existing accounts.
"""

import hashlib
import hmac
import secrets

ALGORITHM = "pbkdf2_sha256"
PBKDF2_ITERATIONS = 200_000


def _digest(password: str, salt_hex: str, iterations: int) -> str:
    return hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), bytes.fromhex(salt_hex), iterations).hex()


def hash_password(password: str, salt_hex: str | None = None) -> tuple[str, str]:
    """Return (salt, stored hash). A new random salt is made if none is given."""
    salt_hex = salt_hex or secrets.token_bytes(16).hex()
    iterations = PBKDF2_ITERATIONS
    return salt_hex, f"{ALGORITHM}${iterations}${_digest(password, salt_hex, iterations)}"


def verify_password(password: str, salt_hex: str, stored: str) -> bool:
    """Check a password in constant time, so timing does not leak how close it was."""
    if not salt_hex or not stored:
        return False
    parts = stored.split("$")
    if len(parts) != 3 or parts[0] != ALGORITHM or not parts[1].isdigit():
        return False
    candidate = _digest(password, salt_hex, int(parts[1]))
    return hmac.compare_digest(candidate, parts[2])


def new_token() -> str:
    """Random session token that is safe to put in a header."""
    return secrets.token_urlsafe(32)
