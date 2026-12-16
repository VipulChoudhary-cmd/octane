"""Validation and metadata stripping for user-submitted evidence images."""

from io import BytesIO
import warnings

from PIL import Image, ImageOps, UnidentifiedImageError


class InvalidEvidenceImage(ValueError):
    """The uploaded bytes are not a supported, safely decodable still image."""


_FORMATS = {
    "JPEG": ("image/jpeg", "jpg"),
    "PNG": ("image/png", "png"),
    "WEBP": ("image/webp", "webp"),
}


def thumbnail(content: bytes) -> bytes:
    # Operate only on the stored, sanitized evidence. Never change its bytes.
    with Image.open(BytesIO(content)) as image:
        image.thumbnail((480, 480), Image.Resampling.LANCZOS)
        output = BytesIO()
        image.convert("RGB").save(output, format="JPEG", quality=85)
        return output.getvalue()


def sanitize_image(content: bytes, allowed_mime_types: list[str], max_pixels: int) -> tuple[bytes, str, str]:
    """Decode, validate, and re-encode an image without copying EXIF metadata."""
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(BytesIO(content)) as source:
                source_format = source.format
                source.verify()
            if source_format not in _FORMATS:
                raise InvalidEvidenceImage("Only JPEG, PNG, and WebP images are supported")

            mime_type, extension = _FORMATS[source_format]
            if mime_type not in allowed_mime_types:
                raise InvalidEvidenceImage("This image format is not allowed")

            with Image.open(BytesIO(content)) as source:
                if getattr(source, "n_frames", 1) != 1:
                    raise InvalidEvidenceImage("Animated images are not supported")
                if source.width * source.height > max_pixels:
                    raise InvalidEvidenceImage("Image dimensions are too large")
                decoded = ImageOps.exif_transpose(source)
                decoded.load()

                decoded.info.clear()
                output = BytesIO()
                if source_format == "JPEG":
                    if decoded.mode not in {"RGB", "L"}:
                        decoded = decoded.convert("RGB")
                    decoded.save(output, format="JPEG", quality=90, optimize=True)
                elif source_format == "PNG":
                    decoded.save(output, format="PNG", optimize=True)
                else:
                    if decoded.mode not in {"RGB", "RGBA", "L"}:
                        decoded = decoded.convert("RGBA" if "A" in decoded.getbands() else "RGB")
                    decoded.save(output, format="WEBP", quality=90, method=4)
                if output.tell() <= 2_000_000:
                    return output.getvalue(), mime_type, extension
                if "image/jpeg" not in allowed_mime_types:
                    raise InvalidEvidenceImage("Choose a smaller photograph (2 MB after processing)")
                rgb = decoded.convert("RGB")
                while max(rgb.size) >= 640:
                    for quality in (86, 78, 70):
                        output = BytesIO()
                        rgb.save(output, format="JPEG", quality=quality, optimize=True)
                        if output.tell() <= 1_500_000 or (quality == 70 and output.tell() <= 2_000_000):
                            return output.getvalue(), "image/jpeg", "jpg"
                    rgb.thumbnail(tuple(max(1, int(n * .8)) for n in rgb.size), Image.Resampling.LANCZOS)
                raise InvalidEvidenceImage("Choose a smaller photograph (2 MB after processing)")
    except InvalidEvidenceImage:
        raise
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError, Image.DecompressionBombWarning) as error:
        raise InvalidEvidenceImage("The uploaded file is not a valid supported image") from error
