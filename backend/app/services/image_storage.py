"""Small local-file storage adapter for uploaded evidence images."""

from pathlib import Path
import os
import re
from typing import Protocol
import uuid


_SAFE_KEY = re.compile(r"^[0-9a-f]{32}\.(?:jpg|png|webp)$")


class ImageStorage(Protocol):
    """Storage operations required by the reporting API."""

    def save(self, content: bytes, extension: str) -> str: ...

    def read(self, key: str) -> bytes: ...

    def delete(self, key: str) -> None: ...


class FilesystemImageStorage:
    """Stores image bytes under generated keys, never under a client filename."""

    def __init__(self, directory: str | Path) -> None:
        self.directory = Path(directory).expanduser().resolve()

    def save(self, content: bytes, extension: str) -> str:
        if extension not in {"jpg", "png", "webp"}:
            raise ValueError("Unsupported image extension")
        self.directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        try:
            self.directory.chmod(0o700)
        except OSError:
            # Some filesystems do not implement POSIX mode bits.
            pass
        key = f"{uuid.uuid4().hex}.{extension}"
        destination = self._path_for(key)
        temporary = self.directory / f".{uuid.uuid4().hex}.tmp"
        try:
            with temporary.open("xb") as image_file:
                image_file.write(content)
            try:
                temporary.chmod(0o600)
            except OSError:
                # Some filesystems do not implement POSIX mode bits.
                pass
            os.replace(temporary, destination)
            return key
        finally:
            temporary.unlink(missing_ok=True)

    def delete(self, key: str) -> None:
        self._path_for(key).unlink(missing_ok=True)

    def read(self, key: str) -> bytes:
        return self._path_for(key).read_bytes()

    def path_for(self, key: str) -> Path:
        """Return a validated storage path for serving an existing object."""
        return self._path_for(key)

    def _path_for(self, key: str) -> Path:
        if not _SAFE_KEY.fullmatch(key):
            raise ValueError("Invalid image storage key")
        candidate = (self.directory / key).resolve()
        if candidate.parent != self.directory:
            raise ValueError("Invalid image storage key")
        return candidate
