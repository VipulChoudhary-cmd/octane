"""Manual backup and reconciliation. Run from backend/ on the operator's machine."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

from app.core.config import SUPABASE_CA, settings
from app.services.image_storage import SupabaseStorage, _SAFE_KEY
from scripts.bootstrap import connect

BACKEND = Path(__file__).resolve().parents[1]
REPO = BACKEND if BACKEND == Path("/app") else BACKEND.parent
DOCKER = ["docker", "compose", "exec", "-T"]


def now():
    return datetime.now(timezone.utc).isoformat()


def write(path, data):
    path.write_text(json.dumps(data, indent=2, default=str), encoding="utf8")


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024*1024), b""):
            h.update(block)
    return h.hexdigest()


class DockerStorage:
    bucket = "local"

    def invoke(self, expression, *args):
        return subprocess.check_output(DOCKER + ["backend", "python", "-c",
            "import json,sys; from app.api.v1.endpoints.images import get_image_storage; "
            "store=get_image_storage(); assert not hasattr(store,'bucket'); " + expression, *args])

    def inventory(self):
        return json.loads(self.invoke("print(json.dumps(store.inventory()))"))

    def read(self, key):
        return self.invoke("sys.stdout.buffer.write(store.read(sys.argv[1]))", key)


def snapshot(conn, schema):
    with conn, conn.cursor() as c:
        c.execute(f"""SELECT id,report_id,storage_bucket,storage_path,file_size_bytes,moderation_state,
            deletion_requested_at,deleted_at,uploaded_at FROM {schema}.images ORDER BY id""")
        return [dict(zip([d.name for d in c.description], row)) for row in c.fetchall()]


def reconcile(rows, store):
    objects = store.inventory()
    result = {k: [] for k in ("pending", "retained", "missing", "mismatch", "wrong_bucket", "invalid")}
    tracked = 0
    for row in rows:
        key = row["storage_path"]
        if row["storage_bucket"] != store.bucket:
            result["wrong_bucket"].append(key)
            continue
        if not _SAFE_KEY.fullmatch(key):
            result["invalid"].append(key)
        actual = objects.pop(key, None)
        if row["deleted_at"]:
            if actual is not None:
                result["retained"].append(key)
            continue
        if row["deletion_requested_at"]:
            result["pending"].append(key)
        tracked += row["file_size_bytes"]
        if actual is None:
            result["missing"].append(key)
        elif actual != row["file_size_bytes"]:
            result["mismatch"].append(key)
    return dict(issues=dict(result, orphan=sorted(objects)), tracked_bytes=tracked, checked_at=now())


def export_objects(folder, rows, store):
    images = folder / "evidence"
    images.mkdir()
    manifest = []
    for row in rows:
        if row["deleted_at"] or row["deletion_requested_at"]:
            continue
        key = row["storage_path"]
        if not _SAFE_KEY.fullmatch(key) or store.bucket != row["storage_bucket"]:
            raise ValueError("Invalid storage target")
        data = store.read(key)
        if len(data) != row["file_size_bytes"]:
            raise ValueError("Size mismatch")
        with (images/key).open("xb") as file:
            file.write(data)
        manifest.append(dict(row, sha256=hashlib.sha256(data).hexdigest()))
    write(folder/"manifest.json", manifest)
    return len(manifest)


def dump(path, cloud, schema, database):
    if cloud:
        from sqlalchemy.engine import make_url
        url = make_url(settings.DATABASE_URL)
        env = dict(os.environ, PGHOST=url.host, PGPORT=str(url.port or 5432), PGUSER=url.username,
                   PGPASSWORD=url.password, PGSSLMODE="verify-full", PGSSLROOTCERT=str(SUPABASE_CA))
        command = ["pg_dump"]
    else:
        command = DOCKER + ["db", "pg_dump", "-U", settings.POSTGRES_USER]
        env = os.environ
    with path.open("xb") as output:
        subprocess.run(command+["-Fc", "--no-owner", "--no-acl", "-n", schema, "-d", database],
                       env=env, stdout=output, stderr=subprocess.DEVNULL, check=True)


def checksums(folder):
    return {p.relative_to(folder).as_posix():digest(p) for p in folder.rglob("*")
            if p.is_file() and p.name not in {"checksums.json","COMPLETE"}}


def verify(folder, complete=True):
    if complete and (folder/"COMPLETE").read_text() != digest(folder/"checksums.json"):
        raise ValueError("Missing or corrupt completion marker")
    if checksums(folder) != read(folder/"checksums.json"):
        raise ValueError("Missing, modified or unexpected backup files")
    report = read(folder/"report.json")
    if report["status"] != "complete":
        raise ValueError("Incomplete")
    if report["mode"] != "evidence":
        cmd = ([] if report["target"]=="cloud" else DOCKER+["db"]) + ["pg_restore","--list"]
        with (folder/"database.dump").open("rb") as stream:
            listing = subprocess.check_output(cmd,stdin=stream)
            if b"TABLE DATA" not in listing or b"images" not in listing:
                raise ValueError("Invalid archive")
    if report["mode"] != "database":
        rows = read(folder/"manifest.json")
        if len(rows) != report["objects"] or len({r["id"] for r in rows}) != len(rows):
            raise ValueError("Manifest inconsistency")
        for row in rows:
            key = row["storage_path"]
            if not _SAFE_KEY.fullmatch(key) or row["deleted_at"] or row["deletion_requested_at"]:
                raise ValueError("Unsafe manifest")
            path = folder/"evidence"/key
            if digest(path)!=row["sha256"] or path.stat().st_size!=row["file_size_bytes"]:
                raise ValueError("Evidence checksum mismatch")
    return report


def main():
    p = argparse.ArgumentParser()
    p.add_argument("mode",choices=["full","database","evidence","verify","list","reconcile"])
    p.add_argument("--target",choices=["local","cloud"])
    p.add_argument("--host")
    p.add_argument("--database")
    p.add_argument("--path",type=Path,default=Path("D:/Octane_Backups"))
    args=p.parse_args()
    root=args.path.resolve()
    if root.is_relative_to(REPO):
        p.error("Select a private directory outside the repository")
    if args.mode in ("verify","list"):
        print(json.dumps(verify(root),indent=2))
        if args.mode=="list":
            print(*checksums(root),sep="\n")
        return
    if not all((args.target,args.host,args.database)):
        p.error("Explicit target, host and database required")
    cloud=args.target=="cloud"
    if not cloud and args.database != settings.POSTGRES_DB:
        p.error("Compose backup requires the configured database")
    schema="octane" if cloud else "public"
    store=SupabaseStorage(settings) if cloud else DockerStorage()
    if not cloud:
        # Local Compose uses its published port on the operator's loopback.
        import psycopg2
        if args.host not in ("127.0.0.1","localhost") or settings.ENVIRONMENT!="development":
            p.error("Local backup requires development loopback")
        conn=psycopg2.connect(host=args.host, port=settings.POSTGRES_PORT, dbname=args.database,
                              user=settings.POSTGRES_USER,password=settings.POSTGRES_PASSWORD,connect_timeout=8)
    else:
        conn=connect(args.target,args.database,args.host)
    conn.set_session(readonly=True)
    if args.mode=="reconcile":
        print(json.dumps(reconcile(snapshot(conn,schema),store),indent=2))
        return
    folder=root/datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    folder.mkdir(parents=True,mode=0o700)
    print(folder)
    if os.name=="nt":
        account=subprocess.check_output(["whoami"],text=True).strip()
        subprocess.run(["icacls",str(folder),"/inheritance:r","/grant:r",account+":(OI)(CI)F"],check=True)
    report=dict(start=now(),mode=args.mode,target=args.target,status="incomplete",schema=schema)
    write(folder/"report.json",report)
    try:
        rows=snapshot(conn,schema)
        if args.mode!="evidence":
            dump(folder/"database.dump",cloud,schema,args.database)
        if args.mode!="database":
            report["inventory"]=reconcile(rows,store)
            if any(report["inventory"]["issues"].values()):
                raise ValueError("Reconciliation required")
            report["objects"]=export_objects(folder,rows,store)
            if rows!=snapshot(conn,schema) or any(reconcile(rows,store)["issues"].values()):
                raise ValueError("Evidence changed during backup")
        report.update(end=now(),status="complete")
        write(folder/"report.json",report)
        write(folder/"checksums.json",checksums(folder))
        verify(folder,False)
        (folder/"COMPLETE").write_text(digest(folder/"checksums.json"))
        print("Backup verified")
    except Exception as exc:
        write(folder/"report.json",dict(report,status="incomplete",failure=type(exc).__name__,end=now()))
        raise


if __name__=="__main__":
    try:
        main()
    except Exception as exc:
        sys.exit(f"Operation failed ({type(exc).__name__}). Check target, private configuration and report.")
