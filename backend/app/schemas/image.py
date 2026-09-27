"""Image evidence API response schemas."""

import uuid
from datetime import datetime

from pydantic import BaseModel


class ImageUploadResponse(BaseModel):
    id: uuid.UUID
    report_id: uuid.UUID
    station_id: uuid.UUID
    mime_type: str
    file_size_bytes: int
    uploaded_at: datetime
    image_url: str


class StationImageResponse(ImageUploadResponse):
    reported_at: datetime
    fuel_type_name: str
    availability_status: str
    verification_status: str
    freshness: str
