"""Input validation as small pure functions.

Each function returns the cleaned value or raises ``ValidationError`` with the
field name, so the console and the API can show the same clear message.
"""

import re

from core.constants import (
    NAME_MAX,
    NAME_MIN,
    PASSWORD_MIN,
    SERVICE_BBOX,
)
from core.exceptions import ValidationError
from core.geo import in_bbox

# Bangladesh mobile: 01 + operator digit 3-9 + 8 digits, optional +88 / 88 prefix.
_BD_PHONE = re.compile(r"^(?:\+?88)?(01[3-9]\d{8})$")
_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$")


def clean_text(value, field: str, min_len: int = 1, max_len: int = 500) -> str:
    """Trim spaces, collapse inner whitespace and check the length."""
    if value is None:
        raise ValidationError(field, "is required")
    if not isinstance(value, str):
        raise ValidationError(field, "must be text")
    text = " ".join(value.split())
    if len(text) < min_len:
        if min_len == 1:
            raise ValidationError(field, "is required")
        raise ValidationError(field, f"must be at least {min_len} characters")
    if len(text) > max_len:
        raise ValidationError(field, f"must be at most {max_len} characters")
    return text


def validate_choice(value, options: tuple, field: str) -> str:
    """Accept a value from a fixed tuple of options, ignoring case."""
    if not isinstance(value, str) or not value.strip():
        raise ValidationError(field, f"choose one of {', '.join(options)}")
    for option in options:
        if value.strip().upper() == option.upper():
            return option
    raise ValidationError(field, f"'{value}' is not valid; choose one of {', '.join(options)}")


def parse_float(value, field: str) -> float:
    """Convert text or a number to float, rejecting NaN and infinity."""
    if isinstance(value, bool):
        raise ValidationError(field, "must be a number")
    try:
        number = float(value)
    except (TypeError, ValueError):
        raise ValidationError(field, f"'{value}' is not a number") from None
    if number != number or number in (float("inf"), float("-inf")):
        raise ValidationError(field, "must be a finite number")
    return number


def parse_int(value, field: str, minimum: int | None = None, maximum: int | None = None) -> int:
    """Convert to int and check optional bounds."""
    if isinstance(value, bool):
        raise ValidationError(field, "must be a whole number")
    try:
        number = int(str(value).strip())
    except (TypeError, ValueError):
        raise ValidationError(field, f"'{value}' is not a whole number") from None
    if minimum is not None and number < minimum:
        raise ValidationError(field, f"must be at least {minimum}")
    if maximum is not None and number > maximum:
        raise ValidationError(field, f"must be at most {maximum}")
    return number


def validate_coords(lat, lng, bbox: tuple = SERVICE_BBOX) -> tuple[float, float]:
    """Check that a position is a real coordinate inside the service area."""
    lat_f = parse_float(lat, "latitude")
    lng_f = parse_float(lng, "longitude")
    if not -90 <= lat_f <= 90:
        raise ValidationError("latitude", "must be between -90 and 90")
    if not -180 <= lng_f <= 180:
        raise ValidationError("longitude", "must be between -180 and 180")
    if not in_bbox(lat_f, lng_f, bbox):
        raise ValidationError("location", "is outside the Dhaka service area")
    return round(lat_f, 6), round(lng_f, 6)


def validate_name(value) -> str:
    return clean_text(value, "name", NAME_MIN, NAME_MAX)


def validate_contact(value) -> str:
    """Accept a Bangladesh mobile number (stored as 01XXXXXXXXX) or an email."""
    text = clean_text(value, "contact", 3, 120).replace(" ", "").replace("-", "")
    phone = _BD_PHONE.match(text)
    if phone:
        return phone.group(1)
    if _EMAIL.match(text):
        return text.lower()
    raise ValidationError("contact", "enter a Bangladesh mobile number (01XXXXXXXXX) or an email")


def validate_password(value) -> str:
    """At least PASSWORD_MIN characters with one letter and one digit."""
    if not isinstance(value, str) or len(value) < PASSWORD_MIN:
        raise ValidationError("password", f"must be at least {PASSWORD_MIN} characters")
    if not any(ch.isalpha() for ch in value) or not any(ch.isdigit() for ch in value):
        raise ValidationError("password", "must contain at least one letter and one digit")
    return value
