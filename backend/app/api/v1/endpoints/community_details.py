"""Immediate nearby photo-backed observations, with no catalogue promotion."""
import hashlib
import uuid
from datetime import datetime,timedelta,timezone
from fastapi import APIRouter,Depends,File,Form,HTTPException,Query,Response,UploadFile
from pydantic import ValidationError
from sqlalchemy import select,func,text
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.concurrency import run_in_threadpool
from app.api.deps import get_current_user,get_administrator,get_db
from app.api.v1.endpoints.images import get_image_storage,_read_limited_upload,_decode_slot
from app.api.v1.endpoints.reports import _verify
from app.core.config import settings
from app.models import FuelStation,FuelType,Image,User
from app.models.community_detail import CommunityDetail
from app.schemas.community_detail import CommunityCreate
from app.services.contribution_history import require_station,scope
from app.services.contribution_reliability import transaction_lock
from app.services.ev_charging import CONNECTORS
from app.services.image_processing import sanitize_image,InvalidEvidenceImage
from app.services.image_storage import ImageStorage,CapacityError

router=APIRouter()


def item(row,image,fuel=None):
    return dict(id=str(row.id),station_id=str(row.station_id),label='Community reported',
        fuel_type_id=str(row.fuel_type_id) if row.fuel_type_id else None,
        fuel_name=fuel.name if fuel else None,connector_code=row.connector_code,
        connector_label=CONNECTORS.get(row.connector_code),output_kw=row.output_kw,connector_count=row.connector_count,
        reported_at=row.reported_at.isoformat(),image_id=str(image.id),
        image_url=f'{settings.API_V1_STR}/images/{image.id}',moderation_state=image.moderation_state)


async def listing(station_id,db,limit,offset,hidden=False):
    await require_station(db,station_id)
    query=(select(CommunityDetail,Image,FuelType).join(Image,Image.id==CommunityDetail.image_id)
        .outerjoin(FuelType,FuelType.id==CommunityDetail.fuel_type_id)
        .where(CommunityDetail.station_id==station_id,Image.deleted_at.is_(None),Image.deletion_requested_at.is_(None)))
    if not hidden: query=query.where(Image.moderation_state=='VISIBLE')
    rows=(await db.execute(query.order_by(CommunityDetail.reported_at.desc(),CommunityDetail.id.desc())
        .limit(limit+1).offset(offset))).all()
    return dict(items=[item(*r) for r in rows[:limit]],has_more=len(rows)>limit,limit=limit,offset=offset)


@router.get('/community-detail-options')
async def options():
    return dict(connectors=[dict(code=k,label=v) for k,v in CONNECTORS.items()],
        max_gps_accuracy_m=35,max_effective_distance_m=settings.POSSIBLE_DISTANCE_M,
        max_daily_submissions=10)


@router.get('/stations/{station_id}/community-details')
async def details(station_id:uuid.UUID,response:Response,limit:int=Query(20,ge=1,le=50),
        offset:int=Query(0,ge=0,le=10000),db:AsyncSession=Depends(get_db)):
    response.headers['Cache-Control']='no-store'
    return await listing(station_id,db,limit,offset)


@router.get('/admin/stations/{station_id}/community-details')
async def admin_details(station_id:uuid.UUID,response:Response,limit:int=Query(20,ge=1,le=50),
        offset:int=Query(0,ge=0,le=10000),administrator:User=Depends(get_administrator),db:AsyncSession=Depends(get_db)):
    response.headers['Cache-Control']='no-store'
    return await listing(station_id,db,limit,offset,True)


@router.post('/stations/{station_id}/community-details',status_code=201)
async def submit(station_id:uuid.UUID,response:Response,payload:str=Form(...,max_length=2000),
        image_file:UploadFile=File(...),user:User=Depends(get_current_user),db:AsyncSession=Depends(get_db),
        storage:ImageStorage=Depends(get_image_storage)):
    response.headers['Cache-Control']='private, no-store'
    try: request=CommunityCreate.model_validate_json(payload)
    except ValidationError: raise HTTPException(422,'Choose valid details and a nearby GPS fix') from None
    await require_station(db,station_id)
    raw=await _read_limited_upload(image_file,settings.IMAGE_MAX_FILE_SIZE_BYTES)
    fingerprint=hashlib.sha256(request.model_dump_json().encode()+str(station_id).encode()+raw).hexdigest()
    await transaction_lock(db,'community-user',str(user.id))
    await transaction_lock(db,'community-id',str(request.submission_id))
    previous=await db.get(CommunityDetail,request.submission_id)
    if previous:
        if previous.user_id!=user.id or previous.fingerprint!=fingerprint:
            raise HTTPException(409,'Submission ID already used for different details')
        image=await db.get(Image,previous.image_id)
        if image.moderation_state!='VISIBLE' or image.deletion_requested_at:
            raise HTTPException(409,'This contribution was moderated; it cannot be republished by retrying')
        response.status_code=200
        return item(previous,image,await db.get(FuelType,previous.fuel_type_id) if previous.fuel_type_id else None)
    now=datetime.now(timezone.utc)
    count=await db.scalar(select(func.count()).select_from(CommunityDetail).where(
        CommunityDetail.user_id==user.id,CommunityDetail.reported_at>now-timedelta(days=1)))
    if count>=10: raise HTTPException(429,'Up to 10 photo contributions per day',headers={'Retry-After':'3600'})
    from types import SimpleNamespace
    await _verify(SimpleNamespace(station_id=station_id,latitude=request.latitude,longitude=request.longitude,
        gps_accuracy_meters=request.gps_accuracy_meters),db)
    fuel=await db.get(FuelType,request.fuel_type_id) if request.fuel_type_id else None
    if request.fuel_type_id and (not fuel or not fuel.is_active or fuel.category=='ELECTRIC'):
        raise HTTPException(422,'Choose an active fuel product, or use charging details')
    try:
        async with _decode_slot:
            content,mime,extension=await run_in_threadpool(sanitize_image,raw,settings.IMAGE_ALLOWED_MIME_TYPES,settings.IMAGE_MAX_PIXELS)
    except InvalidEvidenceImage as error: raise HTTPException(422,str(error)) from error
    if len(content)>min(2_000_000,settings.IMAGE_MAX_FILE_SIZE_BYTES): raise HTTPException(413,'Processed image exceeds size limit')
    await db.execute(text('SELECT pg_advisory_xact_lock(91311)'))
    used=await db.scalar(select(func.sum(Image.file_size_bytes)).where(Image.deleted_at.is_(None))) or 0
    if used+len(content)>settings.STORAGE_CAPACITY-settings.STORAGE_MARGIN: raise HTTPException(507,'Photo storage is full; nothing was published')
    try: key=await run_in_threadpool(storage.save,content,extension)
    except CapacityError: raise HTTPException(507,'Photo storage is full; nothing was published') from None
    except OSError: raise HTTPException(503,'Photo storage unavailable; nothing was published') from None
    image=Image(id=uuid.uuid4(),user_id=user.id,station_id=station_id,report_id=None,
        storage_bucket=getattr(storage,'bucket','local'),storage_path=key,file_name=key,mime_type=mime,
        file_size_bytes=len(content),capture_location=None,gps_accuracy_meters=None,captured_at=now,moderation_state='VISIBLE')
    row=CommunityDetail(id=request.submission_id,user_id=user.id,station_id=station_id,image_id=image.id,
        fuel_type_id=request.fuel_type_id,connector_code=request.connector_code,output_kw=request.output_kw,
        connector_count=request.connector_count,fingerprint=fingerprint,reported_at=now)
    try:
        db.add(image); await db.flush(); db.add(row); await db.commit()
    except Exception:
        await db.rollback()
        # A lost acknowledgement may follow a successful commit. Keep referenced bytes.
        try:
            referenced=await db.scalar(select(Image.id).where(Image.storage_path==key))
            if referenced is None: await run_in_threadpool(storage.delete,key)
        except Exception: pass
        raise HTTPException(503,'Could not confirm publication. Retry the same submission.') from None
    return item(row,image,fuel)
