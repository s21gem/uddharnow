"""Photo upload handling with Pillow.

Every upload is opened, checked, resized and saved again as a new JPEG. That
strips EXIF data (including the phone's GPS position) and anything hidden in
the original file. The original file name is never used.
"""

import io
import uuid
from pathlib import Path

from PIL import Image, ImageOps, UnidentifiedImageError

from core.constants import PHOTO_MAX_BYTES
from core.exceptions import ValidationError

ALLOWED_FORMATS = {"JPEG", "PNG", "WEBP"}
MAX_SIDE_PX = 1280


def save_photo(raw: bytes, upload_dir: Path) -> str:
    """Validate and re-encode a photo. Returns the stored path, e.g. 'uploads/<id>.jpg'."""
    if not raw:
        raise ValidationError("photo", "the file is empty")
    if len(raw) > PHOTO_MAX_BYTES:
        raise ValidationError("photo", f"must be at most {PHOTO_MAX_BYTES // (1024 * 1024)} MB")
    try:
        with Image.open(io.BytesIO(raw)) as probe:
            probe.verify()                          # detects truncated or fake image files
        image = Image.open(io.BytesIO(raw))
        if image.format not in ALLOWED_FORMATS:
            raise ValidationError("photo", "must be a JPEG, PNG or WEBP image")
        image = ImageOps.exif_transpose(image)      # keep the photo the right way up
        image = image.convert("RGB")
        image.thumbnail((MAX_SIDE_PX, MAX_SIDE_PX))
    except (UnidentifiedImageError, OSError, SyntaxError):
        raise ValidationError("photo", "is not a readable image") from None

    upload_dir.mkdir(parents=True, exist_ok=True)
    name = f"{uuid.uuid4().hex}.jpg"
    image.save(upload_dir / name, "JPEG", quality=82, optimize=True)   # no exif= argument: metadata dropped
    return f"uploads/{name}"
