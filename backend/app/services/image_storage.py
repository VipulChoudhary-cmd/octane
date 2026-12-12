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

    bucket = "local"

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

    def inventory(self):
        return {p.name: p.stat().st_size for p in self.directory.glob("*")
                if p.is_file() and not p.is_symlink()}


class CapacityError(OSError):
    pass


class SupabaseStorage:
    """Flat private bucket. Never use public or signed URLs."""

    def __init__(self, settings, transport=None):
        self.bucket = settings.STORAGE_BUCKET
        self.root = settings.SUPABASE_URL + "/storage/v1/object"
        self.transport = transport
        key = settings.STORAGE_SECRET
        self.headers = {"apikey": key}
        if not key.startswith("sb_secret_"):
            self.headers["Authorization"] = "Bearer " + key

    def request(self, method, path, **kwargs):
        import httpx
        try:
            with httpx.Client(headers=self.headers, timeout=httpx.Timeout(15, connect=5),
                              transport=self.transport or httpx.HTTPTransport(retries=1)) as client:
                response = client.request(method, self.root + path, **kwargs)
        except httpx.HTTPError:
            raise OSError("Storage unavailable") from None
        if response.status_code == 507:
            raise CapacityError("Storage full")
        if response.status_code in (400, 404):
            try:
                error = response.json()
                if isinstance(error, dict) and (error.get("code") == "NoSuchKey" or
                    (str(error.get("statusCode")) == "404" and error.get("message") == "Object not found")):
                    raise FileNotFoundError("Missing evidence")
            except ValueError:
                pass
        if not response.is_success:
            raise OSError("Storage request failed")
        return response

    def path(self, key):
        if not _SAFE_KEY.fullmatch(key):
            raise ValueError("Invalid evidence key")
        return f"/{self.bucket}/{key}"

    def save(self, content, extension):
        key = f"{uuid.uuid4().hex}.{extension}"
        mime = {"jpg": "jpeg", "png": "png", "webp": "webp"}[extension]
        self.request("POST", self.path(key), content=content,
                     headers={"Content-Type": "image/" + mime, "x-upsert": "false"})
        return key

    def read(self, key):
        return self.request("GET", "/authenticated" + self.path(key)).content

    def delete(self, key):
        self.path(key)
        try:
            self.request("DELETE", "/" + self.bucket, json={"prefixes": [key]})
        except FileNotFoundError:
            pass
        try:
            self.read(key)
        except FileNotFoundError:
            return
        raise OSError("Deletion unconfirmed")

    def inventory(self):
        objects = {}
        while True:
            rows = self.request("POST", "/list/" + self.bucket, json={
                "prefix": "", "limit": 100, "offset": len(objects),
                "sortBy": {"column": "name", "order": "asc"}}).json()
            if not isinstance(rows, list):
                raise OSError("Incomplete inventory")
            for row in rows:
                if row["name"] in objects or not row.get("metadata"):
                    raise OSError("Duplicate item or unexpected directory")
                objects[row["name"]] = int(row["metadata"]["size"])
            if len(rows) < 100:
                return objects
