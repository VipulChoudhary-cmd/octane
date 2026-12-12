"""Explicit, seed-free Octane installation in a private schema."""
import argparse
from pathlib import Path
import subprocess
import sys
import psycopg2
from sqlalchemy.engine import make_url
from app.core.config import SUPABASE_CA, settings

ROOT = Path(__file__).resolve().parents[1]


def connect(target, database, host):
    url = make_url(settings.DATABASE_URL)
    cloud = target == "cloud"
    if (url.database != database or url.host != host or cloud != (settings.ENVIRONMENT == "production")
            or (not cloud and host not in ("db", "localhost", "127.0.0.1"))):
        raise ValueError("Target mismatch")
    conn = psycopg2.connect(**url.translate_connect_args(username="user"), connect_timeout=8,
        **({"sslmode": "verify-full", "sslrootcert": str(SUPABASE_CA)} if cloud else {}))
    with conn, conn.cursor() as c:
        c.execute("SELECT current_database(),current_setting('server_version_num')::int")
        name, version = c.fetchone()
        if name != database or version < 150000:
            raise ValueError("Unsupported target")
    return conn


def main():
    p = argparse.ArgumentParser()
    p.add_argument("target", choices=["local", "cloud"])
    p.add_argument("database")
    p.add_argument("host")
    a = p.parse_args()
    if a.target == "local" and not a.database.endswith("_test"):
        p.error("Use an isolated *_test target")
    conn = connect(a.target, a.database, a.host)
    with conn, conn.cursor() as c:
        c.execute("CREATE SCHEMA IF NOT EXISTS extensions")
        c.execute('CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA extensions')
        c.execute("CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions")
        c.execute("CREATE SCHEMA IF NOT EXISTS octane")
        c.execute("SET search_path=octane,extensions")
        c.execute("REVOKE ALL ON SCHEMA octane FROM PUBLIC")
        if a.target == "cloud":
            c.execute("REVOKE ALL ON SCHEMA octane FROM anon,authenticated")
            for kind in ["TABLES", "SEQUENCES", "FUNCTIONS"]:
                c.execute(f"ALTER DEFAULT PRIVILEGES IN SCHEMA octane REVOKE ALL ON {kind} FROM anon,authenticated,PUBLIC")
        c.execute("SELECT PostGIS_Version(), uuid_generate_v4(), to_regclass('octane.users')")
        if c.fetchone()[2] is None:
            c.execute((ROOT / "init-scripts/01-init-postgis.sql").read_text())
            catalog = (ROOT / "init-scripts/02-seed-data.sql").read_text()
            c.execute(catalog.split("-- 2.")[0].split("ON CONFLICT")[0])
    import os
    subprocess.run([sys.executable, "-m", "alembic", "upgrade", "head"], check=True,
                   env=dict(os.environ, OCTANE_PRIVATE_SCHEMA="1"), cwd=ROOT)
    with conn, conn.cursor() as c:
        if a.target == "cloud":
            for kind in ["TABLES", "SEQUENCES", "FUNCTIONS"]:
                c.execute(f"REVOKE ALL ON ALL {kind} IN SCHEMA octane FROM anon,authenticated,PUBLIC")
        c.execute("SELECT pg_advisory_xact_lock(91309)")
        c.execute("SELECT * FROM station_current_availability LIMIT 0")
        c.execute("""SELECT version_num, (SELECT count(*) FROM fuel_types),
            (SELECT count(*) FROM pg_indexes WHERE schemaname='octane' AND indexdef LIKE '%% USING gist %%'),
            (SELECT count(*) FROM information_schema.columns WHERE table_schema='octane' AND udt_name='geography'),
            (SELECT count(*) FROM pg_constraint WHERE connamespace='octane'::regnamespace AND contype='f'),
            (SELECT count(*) FROM pg_indexes WHERE schemaname='octane' AND indexname='uq_evidence_object'),
            (SELECT count(*) FROM fuel_stations WHERE source='SEED') FROM alembic_version""")
        result = c.fetchone()
        if not result or result[:4] != ("20261212_05",9,3,3) or result[4]<15 or result[5:]!=(1,0):
            raise RuntimeError(f"Unexpected schema counts: {result}")
        print("Verified revision, fuels, GiST, geography, foreign keys, unique object index, seeds:",result)


if __name__ == "__main__":
    main()
