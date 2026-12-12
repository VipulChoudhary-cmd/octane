"""Export reviewed OSM records to a private folder. Import only by approved hash."""
import argparse
from hashlib import sha256
from pathlib import Path
from io import BytesIO
import json
from scripts.bootstrap import connect, ROOT

COLUMNS = {
    "fuel_stations": "id,name,operator,address,city,state,country,postal_code,location,is_verified,verification_status,source,created_by,created_at,updated_at",
    "osm_station_sources": "element_type,element_id,station_id,version,modified_at,imported_at,tags",
    "station_fuel_types": "station_id,fuel_type_id,is_available_product,created_at",
}
QUERIES = {
    "fuel_stations": "SELECT * FROM fuel_stations WHERE source='OSM' AND NOT is_verified AND created_by IS NULL ORDER BY id",
    "osm_station_sources": "SELECT * FROM osm_station_sources WHERE station_id IN (SELECT id FROM fuel_stations WHERE source='OSM') ORDER BY element_type, element_id",
    "station_fuel_types": "SELECT * FROM station_fuel_types WHERE station_id IN (SELECT id FROM fuel_stations WHERE source='OSM') ORDER BY station_id, fuel_type_id"
}


def export(c):
    files = {}
    for name, select in QUERIES.items():
        select = select.replace("*", COLUMNS[name])
        buf = BytesIO()
        c.copy_expert(f"COPY ({select}) TO STDOUT WITH (FORMAT CSV, ENCODING 'UTF8')", buf)
        files[name] = buf.getvalue().decode()
    return json.dumps(files,sort_keys=True).encode()


def main():
    p=argparse.ArgumentParser()
    p.add_argument("mode",choices=["export","local-test","cloud"])
    p.add_argument("host")
    p.add_argument("database")
    p.add_argument("file",type=Path)
    p.add_argument("--approved-hash")
    a=p.parse_args()
    if a.file.resolve().is_relative_to(ROOT if ROOT == Path("/app") else ROOT.parent):
        p.error("Keep exports outside Git")
    conn=connect("cloud" if a.mode=="cloud" else "local",a.database,a.host)
    with conn,conn.cursor() as c:
        c.execute("SET LOCAL timezone='UTC'")
        if a.mode=="export":
            data=export(c)
            with a.file.open("xb") as f:
                f.write(data)
            print("Review before transfer",sha256(data).hexdigest())
            return
        if a.mode=="local-test" and not a.database.endswith("_test"):
            p.error("Use an isolated test database")
        data=a.file.read_bytes()
        if sha256(data).hexdigest()!=a.approved_hash:
            p.error("Review the exact export before importing")
        c.execute("SET LOCAL search_path=octane,extensions")
        c.execute("SELECT count(*) FROM fuel_stations")
        if c.fetchone()[0]:
            raise RuntimeError("Only an empty pilot is supported")
        for table in QUERIES:
            c.copy_expert(f"COPY {table} ({COLUMNS[table]}) FROM STDIN WITH (FORMAT CSV, ENCODING 'UTF8')",
                          BytesIO(json.loads(data)[table].encode()))
        c.execute("""SELECT count(*), (SELECT count(*) FROM osm_station_sources),
            (SELECT count(*) FROM station_fuel_types), bool_and(ST_SRID(location::geometry)=4326
            AND ST_X(location::geometry) BETWEEN 72.995 AND 73.035
            AND ST_Y(location::geometry) BETWEEN 19.015 AND 19.055)
            FROM fuel_stations""")
        if c.fetchone()!=(4,4,1,True) or export(c)!=data:
            raise RuntimeError("Unexpected pilot data. Rolling back")
        print("Verified 4 unverified stations, 4 sources, 1 offering and exact round trip")


if __name__=="__main__":
    main()
