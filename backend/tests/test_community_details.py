import json
import uuid
from datetime import datetime,timezone
from io import BytesIO
from PIL import Image as PILImage
import pytest
from sqlalchemy import text
from app.main import app
from app.api.v1.endpoints.images import get_image_storage
from app.services.image_storage import FilesystemImageStorage
from .test_station_contributions import station_api,payload,PETROL,LAT,LON


def photo():
    f=BytesIO();PILImage.new('RGB',(30,20),(80,160,200)).save(f,format='PNG');return f.getvalue()


@pytest.fixture
async def community(station_api,tmp_path):
    client,headers,engine,*_=station_api
    storage=FilesystemImageStorage(tmp_path)
    app.dependency_overrides[get_image_storage]=lambda:storage
    response=await client.post('/api/v1/stations',json=payload(),headers=headers)
    assert response.status_code==201,response.text
    sid=response.json()['id']
    async with engine.begin() as db:
        await db.execute(text('DELETE FROM station_fuel_types WHERE station_id=:id'),{'id':uuid.UUID(sid)})
    try: yield station_api,sid,storage
    finally:
        app.dependency_overrides.pop(get_image_storage,None)
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM moderation_audit WHERE administrator_id IN (SELECT id FROM users WHERE supabase_user_id=:s)'),{'s':station_api[4]})
            await db.execute(text('DELETE FROM images WHERE user_id IN (SELECT id FROM users WHERE supabase_user_id=:s)'),{'s':station_api[4]})


def data(**changes):
    return dict(submission_id=str(uuid.uuid4()),latitude=LAT,longitude=LON,gps_accuracy_meters=5,fuel_type_id=PETROL)|changes


async def submit(client,headers,sid,request=None,content=None):
    return await client.post(f'/api/v1/stations/{sid}/community-details',headers=headers,
        data={'payload':json.dumps(request or data())},files={'image_file':('observed.png',content if content is not None else photo(),'image/png')})


async def test_missing_fuel_and_photo_publish_immediately_without_catalogue_or_verification_changes(community):
    (client,headers,engine,*_),sid,storage=community
    request=data()
    response=await submit(client,headers,sid,request)
    assert response.status_code==201,response.text
    entry=response.json();assert entry['label']=='Community reported' and entry['fuel_name']
    assert not any(k in entry for k in ['latitude','longitude','user_id','fingerprint'])
    public=await client.get(f'/api/v1/stations/{sid}/community-details')
    assert public.status_code==200 and public.json()['items'][0]['id']==entry['id']
    image=await client.get(entry['image_url']);assert image.status_code==200
    assert PILImage.open(BytesIO(image.content)).getexif()=={}
    retry=await submit(client,headers,sid,request);assert retry.status_code==200 and retry.json()['id']==entry['id']
    assert len(storage.inventory())==1
    async with engine.connect() as db:
        assert (await db.scalar(text('select count(*) from station_fuel_types where station_id=:s'),{'s':uuid.UUID(sid)}))==0
        assert not (await db.scalar(text('select is_verified from fuel_stations where id=:s'),{'s':uuid.UUID(sid)}))


async def test_charging_observation_preserves_connector_details_and_does_not_reclassify_station(community):
    (client,headers,engine,*_),sid,_=community
    request=data(fuel_type_id=None,connector_code='type2_combo',output_kw=60,connector_count=2)
    response=await submit(client,headers,sid,request)
    assert response.status_code==201,response.text
    assert response.json()['connector_label']=='CCS2' and response.json()['output_kw']==60
    assert response.json()['connector_count']==2
    request['output_kw']=120
    assert (await submit(client,headers,sid,request)).status_code==409


@pytest.mark.parametrize('changes',[{'latitude':LAT+.03},{'gps_accuracy_meters':36},{'gps_accuracy_meters':0},
    {'connector_code':'bad','fuel_type_id':None},{'connector_code':'type2','output_kw':50},
    {'connector_count':2},{'role':'ADMIN'},{'fuel_type_id':str(uuid.uuid4())}])
async def test_nearby_policy_and_typed_fields_cannot_be_bypassed(community,changes):
    (client,headers,*_),sid,storage=community
    response=await submit(client,headers,sid,data(**changes))
    assert response.status_code==422,response.text
    assert not storage.inventory()


async def test_requires_sign_in_and_real_photo_and_storage_failure_publishes_nothing(community,monkeypatch):
    (client,headers,engine,*_),sid,storage=community
    assert (await submit(client,{},sid)).status_code==401
    assert (await submit(client,headers,sid,content=b'not an image')).status_code==422
    def fail(*a):raise OSError('test outage')
    monkeypatch.setattr(storage,'save',fail)
    assert (await submit(client,headers,sid)).status_code==503
    async with engine.connect() as db:
        assert (await db.scalar(text('select count(*) from community_station_details where station_id=:s'),{'s':uuid.UUID(sid)}))==0


async def test_admin_can_hide_restore_and_hidden_photo_cannot_be_restored_by_retry(community):
    (client,headers,engine,*_),sid,_=community
    request=data();response=await submit(client,headers,sid,request);entry=response.json()
    url=f"/api/v1/admin/evidence/{entry['image_id']}"
    assert (await client.post(url+'/hide',headers=headers,json={'reason':'Incorrect photo in test'})).status_code==403
    async with engine.begin() as db:
        await db.execute(text("UPDATE users SET role='ADMIN' WHERE id=(SELECT user_id FROM community_station_details WHERE id=:id)"),{'id':uuid.UUID(entry['id'])})
    assert (await client.post(url+'/hide',headers=headers,json={'reason':'Incorrect photo in test'})).status_code==200
    assert (await client.get(entry['image_url'])).status_code==404
    assert not (await client.get(f'/api/v1/stations/{sid}/community-details')).json()['items']
    assert (await submit(client,headers,sid,request)).status_code==409
    assert (await client.get(f'/api/v1/admin/stations/{sid}/community-details',headers=headers)).json()['items'][0]['moderation_state']=='HIDDEN'
    assert (await client.post(url+'/restore',headers=headers,json={'reason':'Restored after test review'})).status_code==200
    assert (await client.get(entry['image_url'])).status_code==200


async def test_quota_and_storage_capacity_prevent_unbounded_free_storage_usage(community,monkeypatch):
    from app.core.config import settings
    (client,headers,*_),sid,storage=community
    monkeypatch.setattr(settings,'STORAGE_CAPACITY',settings.STORAGE_MARGIN)
    assert (await submit(client,headers,sid)).status_code==507
    assert not storage.inventory()
    monkeypatch.setattr(settings,'STORAGE_CAPACITY',10**12)
    for _ in range(10):assert (await submit(client,headers,sid)).status_code==201
    assert (await submit(client,headers,sid)).status_code==429
