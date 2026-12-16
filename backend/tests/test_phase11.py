"""Deployment, durable object lifecycle and missing gate scenarios."""
import asyncio
import io
import uuid
import httpx
import pytest
from PIL import Image
from sqlalchemy import text, event
from app.core.config import Settings, settings
from app.services.image_storage import SupabaseStorage
from app.services.image_processing import sanitize_image
from tests.test_phase10 import reliability_api, PREFIX, create_station, post_report, moderate, png, CNG, PETROL


def test_cloud_configuration():
    with pytest.raises(ValueError):
        Settings(ENVIRONMENT="production", _env_file=None)
    args = dict(ENVIRONMENT="production", DEBUG=False, SUPABASE_URL="https://demo.supabase.co",
                STORAGE_PROVIDER="supabase", STORAGE_SECRET="mock",
                DATABASE_URL="postgresql+asyncpg://user:mock@db.demo.supabase.co/postgres")
    import ssl
    ctx = Settings(**args).connection_args()["ssl"]
    assert ctx.check_hostname and ctx.verify_mode == ssl.CERT_REQUIRED
    assert any(("commonName", "Supabase Root 2021 CA") in rdn
               for cert in ctx.get_ca_certs() for rdn in cert["subject"])
    for invalid in [dict(DEBUG=True),dict(STORAGE_PROVIDER="local"),dict(STORAGE_SECRET=""),
                    dict(STORAGE_PROVIDER="other"),dict(DATABASE_URL=args["DATABASE_URL"]+"?ssl=disable")]:
        with pytest.raises(ValueError):
            Settings(**(args|invalid))


def test_private_storage(monkeypatch):
    objects = {}
    def handler(req):
        assert req.headers["apikey"] == "mock"
        key = req.url.path.split("/")[-1]
        if req.method == "POST":
            objects[key] = req.content
        elif req.method == "DELETE":
            objects.clear()
        elif key not in objects:
            return httpx.Response(404, json={"code":"NoSuchKey"})
        return httpx.Response(200,content=objects.get(key,b""))
    monkeypatch.setattr(settings,"STORAGE_SECRET","mock")
    monkeypatch.setattr(settings,"SUPABASE_URL","https://mock.supabase.co")
    store = SupabaseStorage(settings,httpx.MockTransport(handler))
    key = store.save(png(),"png")
    assert store.read(key)==png()
    store.delete(key)
    store.delete(key)
    with pytest.raises(FileNotFoundError):
        store.read(key)
    with pytest.raises(ValueError):
        store.delete("../escape")
    store.transport = httpx.MockTransport(lambda req: httpx.Response(503))
    with pytest.raises(OSError):
        store.delete(key)


@pytest.mark.parametrize("fmt",["JPEG","PNG","WEBP"])
def test_normalized_size(fmt):
    image = Image.effect_noise((2600,2000),85).convert("RGB")
    stream = io.BytesIO()
    image.save(stream,fmt,quality=96)
    result, mime, ext = sanitize_image(stream.getvalue(),settings.IMAGE_ALLOWED_MIME_TYPES,6_000_000)
    print(fmt, len(stream.getvalue()), len(result))
    assert len(result)<=2_000_000
    assert not Image.open(io.BytesIO(result)).getexif()


async def attach(a,report):
    return await a.client.post(PREFIX+f"/reports/{report}/images",headers=a.headers[0],
        files={"image_file":("photo.png",png(),"image/png")})


async def usage(a):
    return (await a.client.get(PREFIX+"/admin/storage",headers=a.headers[2])).json()


@pytest.mark.concurrency
@pytest.mark.parametrize("hidden_parent",[True,False])
async def test_deletion_lifecycle(reliability_api,monkeypatch,hidden_parent):
    a = reliability_api
    station = await create_station(a)
    report = (await post_report(a,station)).json()["id"]
    initial = (await usage(a))["bytes"]
    response = (await attach(a,report)).json()
    key = response["id"]
    target = f"evidence/{key}"
    size = response["file_size_bytes"]
    assert (await usage(a))["bytes"]==initial+size
    if hidden_parent:
        assert (await moderate(a,f"reports/{report}/hide")).status_code==200
    assert (await moderate(a,target+"/hide")).status_code==200
    assert (await usage(a))["hidden"]>=1
    assert (await moderate(a,target+"/restore")).status_code==200
    for h,status in [({},401),(a.headers[1],403)]:
        assert (await a.client.get(PREFIX+"/admin/storage",headers=h)).status_code==status
        assert (await a.client.post(PREFIX+"/admin/"+target+"/delete",headers=h,
            json=dict(confirm_id=key,reason="Test deletion"))).status_code==status
    assert (await moderate(a,target+"/delete",confirm_id=str(uuid.uuid4()))).status_code==422
    assert (await moderate(a,target+"/delete",confirm_id=key,reason=" ")).status_code==422
    async def remove():
        return await moderate(a,target+"/delete",confirm_id=key)
    with monkeypatch.context() as m:
        def fail(k):
            raise OSError()
        m.setattr(a.storage,"delete",fail)
        assert (await remove()).status_code==503
    assert (await usage(a))["bytes"]==initial+size
    assert (await usage(a))["pending"]>=1
    assert (await moderate(a,target+"/restore")).status_code==409
    assert (await a.client.get(PREFIX+"/images/"+key)).status_code==404
    assert (await a.client.get(PREFIX+"/admin/"+target+"/image",headers=a.headers[2])).status_code==404
    pending = await a.client.get(PREFIX+"/admin/evidence?state=PENDING&sort=largest",headers=a.headers[2])
    assert pending.json()["items"][0]["deletion_pending"]
    statuses = await asyncio.gather(remove(),remove(),remove())
    assert all(r.json()["state"]=="DELETED" for r in statuses)
    assert not a.storage.inventory()
    assert (await usage(a))["bytes"]==initial
    assert (await moderate(a,target+"/restore")).status_code==409
    assert (await attach(a,report)).status_code==(409 if hidden_parent else 410)
    async with a.sessions() as db:
        assert await db.scalar(text("select count(*) from moderation_audit where target_id=:id and action like 'DELETE%'"),dict(id=uuid.UUID(key)))==2
        assert await db.scalar(text("select count(*) from availability_report_items where report_id=:id"),dict(id=uuid.UUID(report)))==1
    detail=(await a.client.get(PREFIX+f"/stations/{station}")).json()
    assert detail["evidence_count"]==0
    assert next(x for x in detail["fuel_types"] if x["id"]==PETROL)["availability_status"]==("UNKNOWN" if hidden_parent else "AVAILABLE")


@pytest.mark.concurrency
async def test_capacity_race(reliability_api,monkeypatch):
    a = reliability_api
    station = await create_station(a)
    reports = [(await post_report(a,station,account=i)).json()["id"] for i in range(2)]
    size=len(sanitize_image(png(),["image/png"],1000)[0])
    limit=(await usage(a))["bytes"]+size
    monkeypatch.setattr(settings,"STORAGE_CAPACITY",limit)
    monkeypatch.setattr(settings,"STORAGE_MARGIN",0)
    async def send(i):
        return await a.client.post(PREFIX+f"/reports/{reports[i]}/images",headers=a.headers[i],
            files={"image_file":("photo.png",png(),"image/png")})
    results=await asyncio.gather(send(0),send(1))
    assert sorted(r.status_code for r in results)==[201,507]
    assert (await usage(a))["level"]=="critical"
    monkeypatch.setattr(settings,"STORAGE_CAPACITY",int(limit*1.2))
    assert (await usage(a))["level"]=="warning"


@pytest.mark.concurrency
async def test_disable_blocks_writer(reliability_api):
    a=reliability_api
    station=await create_station(a)
    async with a.engine.begin() as conn:
        await conn.execute(text("SELECT * FROM fuel_stations WHERE id=:s FOR UPDATE"),dict(s=uuid.UUID(station)))
        await conn.execute(text("UPDATE station_fuel_types SET is_available_product=false WHERE station_id=:s and fuel_type_id=:f"),dict(s=uuid.UUID(station), f=uuid.UUID(PETROL)))
        task=asyncio.create_task(post_report(a,station))
        await asyncio.sleep(.15)
        assert not task.done()
    assert (await task).status_code==422


async def test_decision_audit_rollback(reliability_api):
    a=reliability_api
    station=await create_station(a)
    suggestion=(await a.client.post(PREFIX+f"/stations/{station}/fuel-suggestions",headers=a.headers[0],json={"fuel_type_id":CNG})).json()["id"]
    def fail(conn,cursor,sql,*args):
        if sql.startswith("INSERT INTO moderation_audit"):
            raise RuntimeError("Injected")
    event.listen(a.engine.sync_engine,"before_cursor_execute",fail)
    try:
        assert (await moderate(a,f"fuel-suggestions/{suggestion}/approve")).status_code==500
    finally:
        event.remove(a.engine.sync_engine,"before_cursor_execute",fail)
    assert (await moderate(a,f"fuel-suggestions/{suggestion}/approve")).status_code==200

@pytest.mark.concurrency
async def test_distinct_keys_and_constraints(reliability_api):
    from sqlalchemy.exc import IntegrityError
    a = reliability_api
    station = await create_station(a)
    responses = await asyncio.gather(*(post_report(a, station, key=str(uuid.uuid4())) for _ in range(3)))
    assert sorted(r.status_code for r in responses) == [201, 409, 409]
    for sql in [
        "INSERT INTO contribution_receipts SELECT * FROM contribution_receipts WHERE user_id=:u",
        "INSERT INTO station_fuel_types SELECT * FROM station_fuel_types WHERE station_id=:s",
        "UPDATE station_fuel_types SET fuel_type_id=gen_random_uuid() WHERE station_id=:s",
        "UPDATE contribution_receipts SET operation='STATION' WHERE user_id=:u",
    ]:
        async with a.sessions() as db:
            with pytest.raises(IntegrityError):
                await db.execute(text(sql),dict(u=a.users[0],s=uuid.UUID(station)))
    async with a.sessions() as db:
        assert await db.scalar(text("SELECT count(*) FROM contribution_receipts WHERE user_id=:u"),dict(u=a.users[0]))==1


async def test_admin_contract_matrix(reliability_api):
    from app.main import app
    a = reliability_api
    key = str(uuid.uuid4())
    paths = app.openapi()["paths"]
    for path, spec in paths.items():
        if not path.startswith(PREFIX+"/admin/"):
            continue
        for method in spec:
            import re
            url=re.sub(r"{[^}]+}",key,path)
            if "{action}" in path:
                action="verify" if "verification" in path else "approve" if "suggestions" in path else "hide"
                url=url[:-36]+action
            data=dict(reason="Reviewed isolated fixture")
            if path.endswith("/delete"):
                data.update(confirm_id=key)
            if method=="patch":
                data.update(active=True)
            if method=="post" and path.endswith("/fuels"):
                data.update(fuel_type_id=PETROL)
            # Exercise real administrative request schemas, keeping guest and USER assertions strict.
            accepted = [200,404]
            if path.endswith("/status"):
                data.update(active=True)
            if path.endswith("/availability"):
                data.update(station_id=key, items=[dict(fuel_type_id=PETROL, availability_status="AVAILABLE")])
            if path.endswith("/confirmations"):
                data.update(station_id=key, fuel_type_id=PETROL, report_id=key)
            if path.endswith("/stations/{sid}") or (path.endswith("/stations") and method=="post"):
                data.pop("active", None)
                data.update(name="Admin matrix "+key, address="Test", brand="Test", city="Nerul",
                            state="Maharashtra", country="India", latitude=19.033, longitude=73.016)
                if method=="post":
                    accepted = [201]
            for headers,expected in [({},401),(a.headers[0],403),(a.headers[2],None)]:
                result=await a.client.request(method,url,headers={**headers,"Idempotency-Key":str(uuid.uuid4())},**({} if method=="get" else {"json":data}))
                assert result.status_code in ([expected] if expected else accepted), (path,result.status_code)
    for offset in [0,1]:
        assert (await a.client.get(PREFIX+f"/admin/audit?limit=1&offset={offset}",headers=a.headers[2])).status_code==200


async def test_lost_commit_and_failed_storage(reliability_api,monkeypatch):
    from sqlalchemy.ext.asyncio import AsyncSession
    a=reliability_api
    station=await create_station(a)
    report=(await post_report(a,station)).json()["id"]
    with monkeypatch.context() as patch:
        def fail(*args):
            raise OSError("storage failed")
        patch.setattr(a.storage,"save",fail)
        assert (await attach(a,report)).status_code==500
        assert not a.storage.inventory()
    real=AsyncSession.commit
    async def uncertain(session):
        evidence=any(x.__class__.__name__=="Image" for x in session.new)
        await real(session)
        if evidence:
            raise RuntimeError("lost acknowledgement")
    with monkeypatch.context() as patch:
        patch.setattr(AsyncSession,"commit",uncertain)
        assert (await attach(a,report)).status_code==500
    assert len(a.storage.inventory())==1
    assert (await attach(a,report)).status_code==200


@pytest.mark.parametrize("table",["station_fuel_types","availability_report_items"])
async def test_relationship_failure(reliability_api,table):
    from tests.test_phase10 import station_payload
    a=reliability_api
    station=await create_station(a)
    def fail(conn,cursor,sql,*args):
        if sql.startswith("INSERT INTO "+table):
            raise RuntimeError("injected")
    event.listen(a.engine.sync_engine,"before_cursor_execute",fail)
    try:
        if table=="station_fuel_types":
            result=await a.client.post(PREFIX+"/stations",headers=a.headers[0]|{"Idempotency-Key":str(uuid.uuid4())},
                json=station_payload(latitude=19.046,reporter_latitude=19.046))
        else:
            result=await post_report(a,station,key=str(uuid.uuid4()))
        assert result.status_code==500
    finally:
        event.remove(a.engine.sync_engine,"before_cursor_execute",fail)
    async with a.sessions() as db:
        for table,col,count in [("contribution_receipts","user_id",0),("availability_reports","user_id",0),("fuel_stations","created_by",1)]:
            assert await db.scalar(text(f"select count(*) from {table} where {col}=:u"),dict(u=a.users[0]))==count


def test_backup_integrity_and_reconciliation(tmp_path):
    from scripts.backup import export_objects,write,verify,checksums,reconcile,digest
    from app.services.image_storage import FilesystemImageStorage
    store=FilesystemImageStorage(tmp_path/"source")
    store.bucket="local"
    key=store.save(png(),"png")
    rows=[dict(id="a",storage_path=key,storage_bucket="local",file_size_bytes=len(png()),
               deleted_at=None,deletion_requested_at=None)]
    assert not any(reconcile(rows,store)["issues"].values())
    folder=tmp_path/"backup"
    folder.mkdir()
    assert export_objects(folder,rows,store)==1
    write(folder/"report.json",dict(mode="evidence",objects=1,status="complete"))
    write(folder/"checksums.json",checksums(folder))
    (folder/"COMPLETE").write_text(digest(folder/"checksums.json"))
    verify(folder)
    (folder/"evidence"/key).write_bytes(b"tamper")
    with pytest.raises(ValueError):
        verify(folder)
    assert reconcile([],store)["issues"]["orphan"]==[key]
    assert reconcile([dict(rows[0],deleted_at=True)],store)["issues"]["retained"]==[key]
    assert reconcile([dict(rows[0],file_size_bytes=1)],store)["issues"]["mismatch"]==[key]
    store.delete(key)
    assert reconcile(rows,store)["issues"]["missing"]==[key]


def test_timeout_and_orientation(monkeypatch):
    def timeout(request):
        raise httpx.ReadTimeout("timeout")
    monkeypatch.setattr(settings,"SUPABASE_URL","https://example.supabase.co")
    store=SupabaseStorage(settings,httpx.MockTransport(timeout))
    with pytest.raises(OSError):
        store.save(png(),"png")
    exif=Image.Exif()
    exif[274]=6
    stream=io.BytesIO()
    Image.new("RGB",(100,50)).save(stream,"JPEG",exif=exif)
    content,_,_=sanitize_image(stream.getvalue(),["image/jpeg"],5000)
    normalized=Image.open(io.BytesIO(content))
    assert normalized.size==(50,100) and not normalized.getexif()


@pytest.mark.parametrize("mode",["database","evidence"])
def test_incomplete_backup_safe(tmp_path,monkeypatch,mode):
    import sys
    from scripts import backup
    old=tmp_path/"old"
    old.mkdir()
    (old/"COMPLETE").write_text("prior")
    class Connection:
        def set_session(self,**kwargs):
            pass
    def failure(*args):
        raise OSError("sensitive text")
    monkeypatch.setattr(backup,"connect",lambda *args:Connection())
    monkeypatch.setattr(backup,"snapshot",lambda *args:[])
    monkeypatch.setattr(backup,"reconcile",lambda *args:{"issues":{}})
    monkeypatch.setattr(backup,"dump",failure)
    monkeypatch.setattr(backup,"export_objects",failure)
    monkeypatch.setattr(sys,"argv",["backup",mode,"--target","cloud","--host","example","--database","postgres","--path",str(tmp_path)])
    with pytest.raises(OSError):
        backup.main()
    report=next(tmp_path.glob("*/report.json"))
    assert "sensitive" not in report.read_text()
    assert backup.read(report)["status"]=="incomplete"
    assert not (report.parent/"COMPLETE").exists()
    assert (old/"COMPLETE").read_text()=="prior"
    with pytest.raises(FileNotFoundError):
        backup.verify(report.parent)


@pytest.mark.concurrency
async def test_distinct_station_intentions(reliability_api):
    from tests.test_phase10 import station_payload, LON
    a=reliability_api
    async def submit(payload):
        return await a.client.post(PREFIX+"/stations",
            headers=a.headers[0]|{"Idempotency-Key":str(uuid.uuid4())},json=payload)
    first,second=await asyncio.gather(submit(station_payload()),submit(station_payload()))
    assert sorted([first.status_code,second.status_code])==[201,409]
    original=next(r for r in (first,second) if r.status_code==201).json()["id"]
    distinct=station_payload(name="Other station",brand="Different brand",longitude=LON+.0005,
                             confirmed_distinct_station_ids=[original])
    attempts=await asyncio.gather(submit(distinct),submit(distinct))
    assert sorted(r.status_code for r in attempts)==[201,409]


@pytest.mark.parametrize("status",["VERIFIED","POSSIBLE","MISMATCH"])
async def test_moderation_preserves_geography_and_owner(reliability_api,status):
    a=reliability_api
    station=await create_station(a)
    report=(await post_report(a,station)).json()["id"]
    args=dict(id=uuid.UUID(report),status=status)
    query=text("select user_id,reported_at,verification_status,report_location::text from availability_reports where id=:id")
    async with a.engine.begin() as c:
        await c.execute(text("update availability_reports set verification_status=:status where id=:id"),args)
        before=(await c.execute(query,args)).one()
    for action in ["hide","restore"]:
        assert (await moderate(a,f"reports/{report}/{action}")).status_code==200
        async with a.sessions() as db:
            assert (await db.execute(query,args)).one()==before
