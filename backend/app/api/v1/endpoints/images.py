"""Image evidence upload and retrieval endpoints."""

import asyncio
import uuid
from datetime import datetime, timezone
from fastapi import APIRouter, Depends, File, HTTPException, Query, Response, UploadFile, status
from geoalchemy2 import Geometry
from geoalchemy2.elements import WKTElement
from geoalchemy2.functions import ST_X, ST_Y
from sqlalchemy import cast, select, func, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.concurrency import run_in_threadpool

from app.api.deps import get_current_user, get_db
from app.core.config import settings
from app.models.availability_report import AvailabilityReport
from app.models.availability_report_item import AvailabilityReportItem
from app.models.fuel_type import FuelType
from app.models.image import Image
from app.models.user import User
from app.schemas.image import ImageUploadResponse, StationImageResponse
from app.services.image_processing import InvalidEvidenceImage, sanitize_image
from app.services.image_storage import FilesystemImageStorage, ImageStorage, SupabaseStorage, CapacityError
from app.services.contribution_history import public_images, public_reports, scope
from app.models.fuel_station import FuelStation

router = APIRouter()
_decode_slot = asyncio.Semaphore(1)
# Evidence is deliberately public community information (metadata and sanitized
# bytes). Writes require the report owner; private user/profile data is never listed.


def get_image_storage() -> ImageStorage:
    if settings.STORAGE_PROVIDER == "supabase":
        return SupabaseStorage(settings)
    return FilesystemImageStorage(settings.IMAGE_STORAGE_DIR)


async def _read_limited_upload(upload: UploadFile, max_bytes: int) -> bytes:
    data = bytearray()
    while True:
        chunk = await upload.read(64 * 1024)
        if not chunk:
            break
        data.extend(chunk)
        if len(data) > max_bytes:
            raise HTTPException(
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                detail=f"Image must be {max_bytes // (1024 * 1024)} MB or smaller",
            )
    if not data:
        raise HTTPException(status_code=422, detail="Image file is empty")
    return bytes(data)


def _freshness(reported_at: datetime) -> str:
    now = datetime.now(timezone.utc)
    age = now - reported_at
    if age.total_seconds() < 0:
        return "UNKNOWN"
    if age.total_seconds() <= settings.FRESHNESS_FRESH_MINUTES * 60:
        return "FRESH"
    if age.total_seconds() <= settings.FRESHNESS_RECENT_HOURS * 3600:
        return "RECENT"
    if age.total_seconds() <= settings.FRESHNESS_STALE_HOURS * 3600:
        return "AGING"
    return "STALE"


def _as_station_evidence(row, api_v1_prefix: str) -> StationImageResponse:
    image, reported_at, verification_status, availability_status, fuel_type_name = row
    return StationImageResponse(
        id=image.id,
        report_id=image.report_id,
        station_id=image.station_id,
        mime_type=image.mime_type,
        file_size_bytes=image.file_size_bytes,
        uploaded_at=image.uploaded_at,
        image_url=f"{api_v1_prefix}/images/{image.id}",
        reported_at=reported_at,
        fuel_type_name=fuel_type_name,
        availability_status=availability_status,
        verification_status=verification_status,
        freshness=_freshness(reported_at),
    )


async def _evidence_rows(db: AsyncSession, filter_clause, limit=20, offset=0):
    statement = (
        select(
            Image,
            AvailabilityReport.reported_at,
            AvailabilityReport.verification_status,
            AvailabilityReportItem.status,
            FuelType.name,
        )
        .join(AvailabilityReport, AvailabilityReport.id == Image.report_id)
        .join(AvailabilityReportItem, AvailabilityReportItem.report_id == AvailabilityReport.id)
        .join(FuelType, FuelType.id == AvailabilityReportItem.fuel_type_id)
        .join(FuelStation, FuelStation.id == AvailabilityReport.station_id)
        .where(filter_clause, public_images(), *scope(), Image.station_id == AvailabilityReport.station_id)
        # Legacy list keeps its single-fuel fields. The paged gallery includes all
        # items; choose one deterministic representative here without duplicates.
        .where(AvailabilityReportItem.id == select(AvailabilityReportItem.id)
            .where(AvailabilityReportItem.report_id == AvailabilityReport.id)
            .order_by(AvailabilityReportItem.fuel_type_id).limit(1)
            .correlate(AvailabilityReport).scalar_subquery())
        .order_by(AvailabilityReport.reported_at.desc(), Image.id.desc())
        .limit(limit).offset(offset)
    )
    result = await db.execute(statement)
    return result.all()


@router.post(
    "/reports/{report_id}/images",
    response_model=ImageUploadResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Attach one evidence image to an availability report",
)
async def upload_report_image(
    report_id: uuid.UUID,
    response: Response,
    image_file: UploadFile = File(...),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    storage: ImageStorage = Depends(get_image_storage),
) -> ImageUploadResponse:
    report_result = await db.execute(
        select(
            AvailabilityReport,
            ST_X(cast(AvailabilityReport.report_location, Geometry(srid=4326))).label("longitude"),
            ST_Y(cast(AvailabilityReport.report_location, Geometry(srid=4326))).label("latitude"),
        ).where(AvailabilityReport.id == report_id).with_for_update()
    )
    report_row = report_result.one_or_none()
    if report_row is None:
        raise HTTPException(status_code=404, detail="Availability report not found")
    report, longitude, latitude = report_row
    if report.user_id != user.id:
        raise HTTPException(status_code=403, detail="Only the report owner can upload evidence")
    if getattr(report, "moderation_state", "VISIBLE") != "VISIBLE":
        raise HTTPException(status_code=409, detail="This report is hidden and no longer accepts evidence")

    if getattr(report, "verification_status", None) == "ADMIN":
        from app.api.deps import get_administrator
        await get_administrator(user, db)
    raw_content = await _read_limited_upload(image_file, settings.IMAGE_MAX_FILE_SIZE_BYTES)
    try:
        async with _decode_slot:
            content, mime_type, extension = await run_in_threadpool(
                sanitize_image,
                raw_content,
                settings.IMAGE_ALLOWED_MIME_TYPES,
                settings.IMAGE_MAX_PIXELS,
            )
    except InvalidEvidenceImage as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    if len(content) > min(2_000_000, settings.IMAGE_MAX_FILE_SIZE_BYTES):
        raise HTTPException(status_code=413, detail="Processed image exceeds the size limit")

    existing_id = await db.scalar(select(Image.id).where(Image.report_id == report_id))
    if existing_id is not None:
        # Treat retry after a lost upload response as success. The app retains the
        # same local image for retry and cannot create a second attachment.
        existing = await db.get(Image, existing_id)
        if existing is not None:
            if getattr(existing, "deletion_requested_at", None):
                raise HTTPException(410, "This attachment was permanently removed or is pending deletion")
            response.status_code = status.HTTP_200_OK
            return ImageUploadResponse(
                id=existing.id,
                report_id=existing.report_id,
                station_id=existing.station_id,
                mime_type=existing.mime_type,
                file_size_bytes=existing.file_size_bytes,
                uploaded_at=existing.uploaded_at,
                image_url=f"{settings.API_V1_STR}/images/{existing.id}",
            )

    # Serialize check, save and commit. Waiting uploads see the committed sum
    # under PostgreSQL READ COMMITTED. No durable reservation can become stale.
    await db.execute(text("SELECT pg_advisory_xact_lock(91311)"))
    used = await db.scalar(select(func.sum(Image.file_size_bytes)).where(Image.deleted_at.is_(None))) or 0
    full = {"code": "STORAGE_FULL", "message": "Photo storage is full. Your report is saved. Retry later."}
    if used + len(content) > settings.STORAGE_CAPACITY - settings.STORAGE_MARGIN:
        raise HTTPException(507, full)
    try:
        storage_key = await run_in_threadpool(storage.save, content, extension)
    except CapacityError as error:
        raise HTTPException(507, full) from error
    except OSError as error:
        raise HTTPException(status_code=500, detail="Image storage is unavailable") from error

    evidence = Image(
        id=uuid.uuid4(),
        user_id=report.user_id,
        station_id=report.station_id,
        report_id=report.id,
        storage_bucket=getattr(storage, "bucket", "local"),
        storage_path=storage_key,
        file_name=storage_key,
        mime_type=mime_type,
        file_size_bytes=len(content),
        capture_location=None if longitude is None else WKTElement(f"POINT({longitude} {latitude})", srid=4326),
        gps_accuracy_meters=report.gps_accuracy_meters,
        # The evidence is geotagged to the backend-validated report location. The
        # original camera EXIF timestamp and GPS are deliberately not trusted.
        captured_at=report.reported_at,
    )
    db.add(evidence)
    try:
        await db.commit()
    except IntegrityError as error:
        await db.rollback()
        await run_in_threadpool(storage.delete, storage_key)
        existing = await db.scalar(select(Image.id).where(Image.report_id == report_id))
        if existing is not None:
            saved_image = await db.get(Image, existing)
            if saved_image is not None and not saved_image.deletion_requested_at:
                response.status_code = status.HTTP_200_OK
                return ImageUploadResponse(
                    id=saved_image.id,
                    report_id=saved_image.report_id,
                    station_id=saved_image.station_id,
                    mime_type=saved_image.mime_type,
                    file_size_bytes=saved_image.file_size_bytes,
                    uploaded_at=saved_image.uploaded_at,
                    image_url=f"{settings.API_V1_STR}/images/{saved_image.id}",
                )
        raise HTTPException(status_code=409, detail="This report already has an evidence image") from error
    except Exception as error:
        await db.rollback()
        # Commit acknowledgement can fail AFTER the server committed. Only
        # compensate when a follow-up read proves this file is unreferenced.
        try:
            referenced = await db.scalar(select(Image.id).where(Image.storage_path == storage_key))
            if referenced is None:
                await run_in_threadpool(storage.delete, storage_key)
        except Exception:
            # Retain rather than risk deleting committed evidence during outage.
            pass
        raise HTTPException(status_code=500, detail="Could not save image evidence") from error

    await db.refresh(evidence)
    return ImageUploadResponse(
        id=evidence.id,
        report_id=evidence.report_id,
        station_id=evidence.station_id,
        mime_type=evidence.mime_type,
        file_size_bytes=evidence.file_size_bytes,
        uploaded_at=evidence.uploaded_at,
        image_url=f"{settings.API_V1_STR}/images/{evidence.id}",
    )


@router.get(
    "/reports/{report_id}/images",
    response_model=list[StationImageResponse],
    summary="List evidence attached to an availability report",
)
async def get_report_images(
    report_id: uuid.UUID,
    db: AsyncSession = Depends(get_db),
) -> list[StationImageResponse]:
    rows = await _evidence_rows(db, Image.report_id == report_id)
    return [_as_station_evidence(row, settings.API_V1_STR) for row in rows]


@router.get(
    "/stations/{station_id}/images",
    response_model=list[StationImageResponse],
    summary="List report evidence for a station",
)
async def get_station_images(
    station_id: uuid.UUID,
    limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0, le=100000),
    db: AsyncSession = Depends(get_db),
) -> list[StationImageResponse]:
    rows = await _evidence_rows(db, Image.station_id == station_id, limit, offset)
    return [_as_station_evidence(row, settings.API_V1_STR) for row in rows]


@router.get("/images/{image_id}", summary="Retrieve an evidence image")
async def get_image(
    image_id: uuid.UUID,
    preview: bool = False,
    db: AsyncSession = Depends(get_db),
    storage: ImageStorage = Depends(get_image_storage),
) -> Response:
    image = await db.get(Image, image_id)
    if image is None or getattr(image, "moderation_state", "VISIBLE") != "VISIBLE":
        raise HTTPException(status_code=404, detail="Image not found")
    eligible = await db.scalar(select(AvailabilityReport.id)
        .join(FuelStation, FuelStation.id == AvailabilityReport.station_id)
        .where(AvailabilityReport.id == image.report_id, FuelStation.id == image.station_id,
            public_reports(), *scope()))
    if not eligible:
        from app.models.community_detail import CommunityDetail
        if getattr(image,'deletion_requested_at',None) is not None:
            raise HTTPException(status_code=404, detail="Image not found")
        eligible=await db.scalar(select(CommunityDetail.id).join(FuelStation, FuelStation.id==CommunityDetail.station_id)
            .where(CommunityDetail.image_id==image.id,CommunityDetail.station_id==image.station_id,
                *scope()))
        if not eligible: raise HTTPException(status_code=404, detail="Image not found")
    try:
        content = await run_in_threadpool(storage.read, image.storage_path)
    except (FileNotFoundError, ValueError) as error:
        raise HTTPException(status_code=404, detail="Image not found") from error
    if preview:
        from app.services.image_processing import thumbnail
        try:
            content = await run_in_threadpool(thumbnail, content)
        except (OSError, ValueError) as error:
            raise HTTPException(404, detail="Preview unavailable") from error
        return Response(content=content, media_type="image/jpeg", headers={"Cache-Control": "no-store"})
    return Response(
        content=content,
        media_type=image.mime_type,
        headers={"Cache-Control": "no-store"},
    )
