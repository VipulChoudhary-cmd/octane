"""Authenticated nearby crowd reports. Latest report wins and expires in one hour."""
import uuid
from datetime import timedelta
from fastapi import APIRouter, Depends, HTTPException, Response
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.deps import get_current_user, get_db
from app.api.v1.endpoints.reports import _verify
from app.models.crowd_report import CrowdReport
from app.models.user import User
from app.schemas.crowd import CrowdCreate, CrowdCreated, CrowdStatus
from app.services.contribution_history import require_station
from app.services.contribution_reliability import transaction_lock
from app.services.station_discovery import utc_now

router = APIRouter()
LIFETIME = timedelta(hours=1)


@router.get('/stations/{station_id}/crowd', response_model=CrowdStatus)
async def crowd_status(station_id: uuid.UUID, response: Response, db: AsyncSession = Depends(get_db)):
    response.headers['Cache-Control'] = 'no-store'
    await require_station(db, station_id)
    now = utc_now()
    conditions = (CrowdReport.station_id == station_id, CrowdReport.reported_at > now - LIFETIME,
                  CrowdReport.reported_at <= now)
    row = (await db.execute(select(CrowdReport, func.count().over()).where(*conditions)
        .order_by(CrowdReport.reported_at.desc(), CrowdReport.user_id).limit(1))).first()
    latest, count = row if row else (None, 0)
    return CrowdStatus(station_id=station_id, evaluated_at=now, report_count=count,
        **(dict(level=latest.level, reported_at=latest.reported_at,
                expires_at=latest.reported_at + LIFETIME) if latest else {}))


@router.post('/stations/{station_id}/crowd', response_model=CrowdCreated, status_code=201)
async def submit_crowd(station_id: uuid.UUID, request: CrowdCreate, response: Response,
                       user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    response.headers['Cache-Control'] = 'private, no-store'
    await require_station(db, station_id)
    # Serialise account writes across workers, including different stations.
    await transaction_lock(db, 'crowd-user', str(user.id))
    row = await db.get(CrowdReport, (station_id, user.id))
    if row and row.submission_id == request.submission_id:
        if row.level != request.level:
            raise HTTPException(409, 'This submission key was already used for another crowd level')
        return CrowdCreated(station_id=station_id, level=row.level, reported_at=row.reported_at,
                            expires_at=row.reported_at + LIFETIME)
    now = utc_now()
    latest = await db.scalar(select(func.max(CrowdReport.reported_at)).where(CrowdReport.user_id == user.id))
    if latest and latest > now - timedelta(seconds=30):
        raise HTTPException(429, 'Please wait 30 seconds before another crowd report', headers={'Retry-After': '30'})
    if row and row.reported_at > now - timedelta(minutes=5):
        raise HTTPException(429, 'You can update this station crowd report every 5 minutes', headers={'Retry-After': '300'})
    # Reuse the existing GPS distance policy, without persisting the location.
    from types import SimpleNamespace
    await _verify(SimpleNamespace(station_id=station_id, latitude=request.latitude,
        longitude=request.longitude, gps_accuracy_meters=request.gps_accuracy_meters), db)
    if row is None:
        row = CrowdReport(station_id=station_id, user_id=user.id)
        db.add(row)
    row.level = request.level
    row.submission_id = request.submission_id
    row.reported_at = now
    await db.commit()
    return CrowdCreated(station_id=station_id, level=row.level, reported_at=now, expires_at=now + LIFETIME)
