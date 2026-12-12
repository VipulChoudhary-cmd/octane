"""Real HTTP smoke on an ephemeral server and an explicitly isolated test DB.

Never points the test server or provisioning CLI at the development database.
JWTs are synthetic test credentials, not real Supabase sessions.
"""
import asyncio
from datetime import datetime, timedelta, timezone
from io import BytesIO
import os
from pathlib import Path
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory
import uuid
import httpx
from jose import jwt
from PIL import Image
from sqlalchemy import text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import create_async_engine


async def main():
    url = os.environ.get('TEST_DATABASE_URL', '')
    target = make_url(url)
    if not target.database or 'test' not in target.database or target.host not in {'db', 'localhost', '127.0.0.1'}:
        raise RuntimeError('An explicitly isolated local TEST_DATABASE_URL is required')
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    subjects = [uuid.uuid4(), uuid.uuid4()]
    ids = []
    groups = 0
    secret = 'phase10-ephemeral-http-test-secret-only'
    engine = create_async_engine(url, echo=False)
    child = None
    with TemporaryDirectory(prefix='octane-phase10-http-') as directory:
        env = dict(os.environ, DATABASE_URL=url, DEBUG='false', SUPABASE_URL='https://phase10-http.invalid',
            SUPABASE_JWT_ALGORITHM='HS256', SUPABASE_JWT_SECRET=secret, IMAGE_STORAGE_DIR=directory)
        try:
            child = subprocess.Popen([sys.executable, '-m', 'uvicorn', 'app.main:app', '--host', '127.0.0.1', '--port', str(port)],
                env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            async with httpx.AsyncClient(base_url=f'http://127.0.0.1:{port}', timeout=10) as client:
                for attempt in range(60):
                    try:
                        if (await client.get('/health')).status_code == 200:
                            break
                    except httpx.TransportError:
                        pass
                    if child.poll() is not None:
                        raise RuntimeError('Isolated HTTP server exited')
                    await asyncio.sleep(.2)
                else:
                    raise RuntimeError('Isolated HTTP server did not become ready')
                headers = []
                for subject in subjects:
                    token = jwt.encode(dict(sub=str(subject), email=f'{subject}@phase10-http-tests.invalid',
                        iss='https://phase10-http.invalid/auth/v1', aud='authenticated', role='authenticated',
                        exp=datetime.now(timezone.utc) + timedelta(minutes=5)), secret, algorithm='HS256')
                    headers.append({'Authorization': 'Bearer ' + token})
                    profile = await client.get('/api/v1/users/me', headers=headers[-1])
                    assert profile.status_code == 200 and profile.json()['role'] == 'USER'
                    ids.append(uuid.UUID(profile.json()['id']))
                groups += 1
                assert (await client.get('/api/v1/admin/stations')).status_code == 401
                assert (await client.get('/api/v1/admin/stations', headers=headers[0])).status_code == 403
                groups += 1
                # Explicitly selects the isolated profile; no real account grant.
                subprocess.run([sys.executable, '-m', 'scripts.manage_administrators', 'grant', '--user-id', str(ids[1]),
                    '--reason', 'Explicit isolated HTTP smoke identity'], env=env, check=True, stdout=subprocess.DEVNULL)
                assert (await client.get('/api/v1/users/me', headers=headers[1])).json()['role'] == 'ADMIN'
                for path in ['stations', 'reports', 'evidence', 'fuel-suggestions', 'audit']:
                    assert (await client.get('/api/v1/admin/' + path, headers=headers[1])).status_code == 200
                    groups += 1
                station_data = dict(name='Isolated HTTP smoke station', brand='Test only', address='Isolated test Nerul',
                    latitude=19.0525, longitude=73.0325, reporter_latitude=19.0525, reporter_longitude=73.0325,
                    gps_accuracy_meters=5, fuel_type_ids=['00000000-0000-0000-0000-000000000001'])
                keyed = headers[0] | {'Idempotency-Key': str(uuid.uuid4())}
                first = await client.post('/api/v1/stations', headers=keyed, json=station_data)
                assert first.status_code == 201, first.text
                # Exercise recovery on a separate process, including a failed DB connection.
                for offline in (True, False):
                    child.terminate()
                    child.wait(timeout=10)
                    config = dict(env, DATABASE_URL=target.set(host="127.0.0.1", port=1).render_as_string(hide_password=False)) if offline else env
                    child = subprocess.Popen([sys.executable, '-m', 'uvicorn', 'app.main:app', '--host', '127.0.0.1', '--port', str(port)],
                        env=config, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    for _ in range(100):
                        try:
                            health = await client.get('/health')
                            break
                        except httpx.TransportError:
                            await asyncio.sleep(.2)
                    else:
                        raise RuntimeError('Restart failed')
                    assert health.status_code == (503 if offline else 200)
                    assert (await client.get('/api/v1/health')).status_code == health.status_code
                    if offline:
                        failure = await client.post('/api/v1/stations', headers=keyed, json=station_data)
                        assert failure.status_code == 503 and "postgres" not in failure.text.lower()
                    else:
                        paths = (await client.get('/api/v1/openapi.json')).json()['paths']
                        assert '/api/v1/admin/evidence' in paths and '/api/v1/reports/availability' in paths
                        assert (await client.get('/api/v1/admin/evidence?limit=101', headers=headers[1])).status_code == 422
                        assert (await client.get('/api/v1/stations/invalid')).status_code == 422
                repeated = await client.post('/api/v1/stations', headers=keyed, json=station_data)
                assert first.json() == repeated.json()
                station_id = first.json()['id']
                groups += 1
                report_data = dict(station_id=station_id, fuel_type_id=station_data['fuel_type_ids'][0], availability_status='AVAILABLE',
                    latitude=19.0525, longitude=73.0325, gps_accuracy_meters=5)
                keyed = headers[0] | {'Idempotency-Key': str(uuid.uuid4())}
                report = await client.post('/api/v1/reports/availability', headers=keyed, json=report_data)
                assert report.status_code == 201
                assert (await client.post('/api/v1/reports/availability', headers=keyed, json=report_data)).json() == report.json()
                report_id = report.json()['id']
                groups += 1
                buffer = BytesIO()
                Image.new('RGB', (12, 12), 'orange').save(buffer, format='PNG')
                upload_path = f'/api/v1/reports/{report_id}/images'
                image = await client.post(upload_path, headers=headers[0], files={'image_file': ('fixture.png', buffer.getvalue(), 'image/png')})
                assert image.status_code == 201
                image_id = image.json()['id']
                assert (await client.post(upload_path, headers=headers[0], files={'image_file': ('fixture.png', buffer.getvalue(), 'image/png')})).json()['id'] == image_id
                groups += 1
                reason = {'reason': 'Reviewed isolated HTTP smoke content'}
                assert (await client.post(f'/api/v1/admin/stations/{station_id}/verification/verify', headers=headers[1], json=reason)).status_code == 200
                assert (await client.get(f'/api/v1/stations/{station_id}')).json()['is_verified'] is True
                groups += 1
                cng = '00000000-0000-0000-0000-000000000003'
                suggestion = await client.post(f'/api/v1/stations/{station_id}/fuel-suggestions', headers=headers[0], json={'fuel_type_id': cng})
                assert suggestion.status_code == 201
                assert (await client.post(f'/api/v1/admin/fuel-suggestions/{suggestion.json()["id"]}/approve', headers=headers[1], json=reason)).status_code == 200
                fuels = (await client.get(f'/api/v1/stations/{station_id}')).json()['fuel_types']
                assert next(f for f in fuels if f['id'] == cng)['availability_status'] == 'UNKNOWN'
                groups += 1
                assert (await client.post(f'/api/v1/admin/evidence/{image_id}/hide', headers=headers[1], json=reason)).status_code == 200
                assert (await client.get(f'/api/v1/images/{image_id}')).status_code == 404
                assert (await client.get(f'/api/v1/admin/evidence/{image_id}/image', headers=headers[1])).status_code == 200
                assert (await client.get('/api/v1/users/me/evidence', headers=headers[0])).json()['items'][0]['image_url'] is None
                groups += 1
                assert (await client.post(f'/api/v1/admin/reports/{report_id}/hide', headers=headers[1], json=reason)).status_code == 200
                assert all(f['availability_status'] == 'UNKNOWN' for f in (await client.get(f'/api/v1/stations/{station_id}')).json()['fuel_types'])
                assert (await client.get('/api/v1/users/me/stats', headers=headers[0])).json()['reports'] == 1
                groups += 1
                audit = (await client.get('/api/v1/admin/audit', headers=headers[1])).json()['items']
                assert len([a for a in audit if a['administrator_id'] == str(ids[1])]) >= 5
                subprocess.run([sys.executable, '-m', 'scripts.manage_administrators', 'revoke', '--user-id', str(ids[1]),
                    '--reason', 'Completed isolated HTTP smoke verification'], env=env, check=True, stdout=subprocess.DEVNULL)
                assert (await client.get('/api/v1/admin/audit', headers=headers[1])).status_code == 403
                groups += 1
                print(f'{groups} isolated real-HTTP authenticated/admin smoke groups passed; test JWTs and explicit test-only CLI grant/revoke. No development writes.')
        finally:
            if child is not None:
                child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()
            async with engine.begin() as db:
                await db.execute(text('DELETE FROM moderation_audit WHERE administrator_id=ANY(:ids) OR target_id=ANY(:ids)'), {'ids': ids})
                await db.execute(text('DELETE FROM fuel_suggestions WHERE user_id=ANY(:ids) OR decided_by=ANY(:ids)'), {'ids': ids})
                await db.execute(text('DELETE FROM images WHERE user_id=ANY(:ids)'), {'ids': ids})
                await db.execute(text('DELETE FROM availability_reports WHERE user_id=ANY(:ids)'), {'ids': ids})
                await db.execute(text('DELETE FROM fuel_stations WHERE created_by=ANY(:ids)'), {'ids': ids})
                await db.execute(text('DELETE FROM users WHERE supabase_user_id=ANY(:subjects)'), {'subjects': subjects})
            await engine.dispose()


if __name__ == '__main__':
    asyncio.run(main())
