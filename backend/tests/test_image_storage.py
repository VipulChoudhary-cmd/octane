from io import BytesIO

import pytest
from PIL import Image

from app.services.image_processing import InvalidEvidenceImage, sanitize_image
from app.services.image_storage import FilesystemImageStorage


def _image_bytes(image_format: str, **save_options) -> bytes:
    image = Image.new("RGB", (12, 8), color=(50, 110, 180))
    output = BytesIO()
    image.save(output, format=image_format, **save_options)
    return output.getvalue()


@pytest.mark.parametrize(
    ("image_format", "mime_type", "extension"),
    [
        ("JPEG", "image/jpeg", "jpg"),
        ("PNG", "image/png", "png"),
        ("WEBP", "image/webp", "webp"),
    ],
)
def test_sanitize_accepts_supported_decodable_images(image_format, mime_type, extension):
    sanitized, detected_mime_type, detected_extension = sanitize_image(
        _image_bytes(image_format), ["image/jpeg", "image/png", "image/webp"], 1000
    )
    with Image.open(BytesIO(sanitized)) as decoded:
        decoded.verify()
    assert detected_mime_type == mime_type
    assert detected_extension == extension


def test_sanitize_rejects_malformed_and_unsupported_files():
    with pytest.raises(InvalidEvidenceImage):
        sanitize_image(b"this is not an image", ["image/jpeg", "image/png", "image/webp"], 1000)
    with pytest.raises(InvalidEvidenceImage, match="JPEG, PNG, and WebP"):
        sanitize_image(_image_bytes("GIF"), ["image/jpeg", "image/png", "image/webp"], 1000)


def test_sanitize_rejects_images_above_pixel_limit():
    with pytest.raises(InvalidEvidenceImage, match="dimensions"):
        sanitize_image(_image_bytes("PNG"), ["image/png"], 10)


def test_sanitize_removes_exif_metadata():
    source = Image.new("RGB", (12, 8), color=(50, 110, 180))
    exif = Image.Exif()
    exif[271] = "Private Camera Model"
    original = BytesIO()
    source.save(original, format="JPEG", exif=exif)

    sanitized, _, _ = sanitize_image(
        original.getvalue(), ["image/jpeg"], 1000
    )
    with Image.open(BytesIO(sanitized)) as decoded:
        assert not decoded.getexif()


def test_storage_uses_generated_names_and_rejects_path_traversal(tmp_path):
    storage = FilesystemImageStorage(tmp_path / "evidence")
    key = storage.save(b"validated image", "png")
    assert key.endswith(".png")
    assert storage.path_for(key).read_bytes() == b"validated image"
    with pytest.raises(ValueError):
        storage.path_for("../outside.png")
    storage.delete(key)
    assert not storage.path_for(key).exists()
