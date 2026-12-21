"""Bounded OSM import. Safe default is a database-enforced read-only dry run.

Use --area navi-mumbai for a region-wide insert-only expansion.
"""
import argparse
import asyncio
import json
from pathlib import Path
import sys

from sqlalchemy import text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.core.config import settings
from app.services.contribution_reliability import station_write_lock
from app.services.osm_import import (
    AREAS, OsmImportError, fetch_overpass, markdown_report, persist_plan, plan_import, validate_response,
)


def parser():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--area", choices=AREAS, action="append", default=[],
                   help="Repeat to combine locality windows in one insert-only plan")
    p.add_argument("--input", type=Path, help="Previously saved Overpass JSON; no network request")
    p.add_argument('--ev-only', action='store_true', help='Append charging amenities only; retain EV/unknown duplicate review')
    p.add_argument("--snapshot", type=Path, help="Save a successful validated retrieval for reuse")
    mode = p.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="Default: plan only; no DB writes")
    mode.add_argument("--apply", action="store_true", help="Commit unambiguous operations only")
    mode.add_argument("--fetch-only", action="store_true", help="Retrieve/save without connecting to a database")
    p.add_argument("--expect-database", help="Required for apply: explicitly confirm the database name")
    p.add_argument("--report-prefix", type=Path, default=Path("data/osm/nerul-report"), help="Write .json and .md reports")
    return p


def target_database(url, *, apply, expected):
    target = make_url(url)
    # Host/database only; never print URLs, credentials, query strings or driver errors.
    label = f"{target.host}:{target.port or 5432}/{target.database}"
    if apply and (settings.ENVIRONMENT != "development" or target.host not in {"db", "localhost", "127.0.0.1", "::1"}
                  or not expected or expected != target.database):
        raise OsmImportError("Apply requires development environment, local database host, and matching --expect-database NAME")
    return label


async def execute_import(sessions, data, *, apply=False, areas=(), announce=None, ev_only=False):
    async with sessions() as db:
        async with db.begin():
            if apply:
                # Same transaction lock/order as community station creation.
                await station_write_lock(db)
                await db.execute(text("LOCK TABLE fuel_stations IN SHARE ROW EXCLUSIVE MODE"))
            else:
                await db.execute(text("SET TRANSACTION READ ONLY"))
            report = await plan_import(db, data, areas=areas, ev_only=ev_only)
            if announce:
                announce(report)
            if apply:
                await persist_plan(db, report)
        # Mark success only after transaction commit returned.
        report["applied"] = apply
        report["status"] = "applied" if apply else "dry_run"
        report["executed"] = dict(inserted=report["summary"]["inserts"] if apply else 0,
            updated=report["summary"]["updates"] if apply else 0,
            new_fuel_associations=report["summary"]["new_fuel_associations"] if apply else 0)
        return report


def save_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


async def run(args):
    engine = None
    report = None
    try:
        if args.fetch_only and not args.snapshot:
            raise OsmImportError("--fetch-only requires --snapshot PATH")
        label = None if args.fetch_only else target_database(settings.DATABASE_URL, apply=args.apply, expected=args.expect_database)
        data = json.loads(args.input.read_text(encoding="utf-8-sig")) if args.input else await fetch_overpass(areas=args.area)
        validate_response(data, require_count=bool(data.get("octane_retrieval")) if isinstance(data, dict) else False)
        if data.get("octane_retrieval") and set(data["octane_retrieval"].get("areas", [])) != set(args.area):
            raise OsmImportError("Use the same --area selection as the retrieved snapshot")
        if args.snapshot:
            save_json(args.snapshot, data)
        if args.fetch_only:
            print(f"Validated snapshot saved: {len(validate_response(data))} raw OSM elements")
            return 0
        print(f"Target database: {label}. Mode: {'APPLY' if args.apply else 'DRY RUN (read only)'}. Returns no credentials.", flush=True)
        engine = create_async_engine(settings.DATABASE_URL, echo=False)
        sessions = async_sessionmaker(engine, expire_on_commit=False)
        report = await execute_import(sessions, data, apply=args.apply, areas=args.area, ev_only=args.ev_only,
            announce=lambda r: print("Proposed operations before persistence: " + json.dumps(r["summary"], sort_keys=True), flush=True))
        report["target_database"] = label
        save_json(args.report_prefix.with_suffix(".json"), report)
        args.report_prefix.with_suffix(".md").write_text(markdown_report(report), encoding="utf-8")
        print(f"{report['status']}: {json.dumps(report['executed'])}; reports: {args.report_prefix}.json/.md", flush=True)
        # Valid partial imports remain successful, with a distinct review exit code.
        return 2 if report["summary"]["skipped"] else 0
    except Exception as error:
        message = ("Database import committed, but report output failed; rerun a dry run to inspect the committed state."
            if report is not None and report.get("applied") else str(error) if isinstance(error, OsmImportError) else (
            "Input/report file could not be read or written" if isinstance(error, OSError) else
            "Invalid input JSON" if isinstance(error, (ValueError, UnicodeError)) else
            "Database/import operation failed; any active transaction was rolled back. Check schema and target locally."))
        print(f"Import failed: {message}", file=sys.stderr)
        # Never present a previous successful report as this run's result.
        try:
            save_json(args.report_prefix.with_suffix(".failure.json"), dict(status="failed", error=message))
        except OSError:
            pass
        return 1
    finally:
        if engine is not None:
            await engine.dispose()


def main():
    return asyncio.run(run(parser().parse_args()))


if __name__ == "__main__":
    sys.exit(main())
