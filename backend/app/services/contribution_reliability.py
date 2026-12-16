"""PostgreSQL locks last until transaction end; no in-process locking."""
import hashlib
import json
import uuid
from fastapi import HTTPException
from sqlalchemy import text
from app.models.reliability import ContributionReceipt

STATION_WRITE_LOCK = 91309  # Shared with the Phase 9 importer, across processes.


async def transaction_lock(db, *parts):
    digest = hashlib.sha256(json.dumps(parts, separators=(",", ":")).encode()).digest()
    await db.execute(text("SELECT pg_advisory_xact_lock(:key)"),
                     {"key": int.from_bytes(digest[:8], "big", signed=True)})


async def station_write_lock(db):
    await db.execute(text("SELECT pg_advisory_xact_lock(:key)"), {"key": STATION_WRITE_LOCK})


def fingerprint(request):
    data = request.model_dump(mode="json")
    for field in ("fuel_type_ids", "confirmed_distinct_station_ids"):
        if field in data:
            data[field] = sorted(data[field])
    # Parsed floats normalize integers to floats; signed zero has no meaning here.
    data = {k: 0.0 if isinstance(v, float) and v == 0 else v for k, v in data.items()}
    return hashlib.sha256(json.dumps(data, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()).hexdigest()


async def replay(db, user_id, operation, key, request):
    if key is None:
        return None
    await transaction_lock(db, "receipt", str(user_id), operation, str(key))
    receipt = await db.get(ContributionReceipt, (user_id, operation, key))
    if receipt is None:
        return None
    if receipt.fingerprint != fingerprint(request):
        raise HTTPException(409, detail={"code": "IDEMPOTENCY_CONFLICT", "message": "This submission key was already used for different information."})
    return receipt.response


def record_receipt(db, user_id, operation, key, request, response):
    if key is not None:
        if operation in ("BATCH", "ADMIN_UPDATE", "ADMIN_CONFIRM", "ADMIN_CREATE"):
            resource = {"station_id": response.station_id}
        elif operation == "CONFIRM":
            resource = {"report_id": response.report_id}
        else:
            resource = {"report_id" if operation == "REPORT" else "station_id": response.id}
        db.add(ContributionReceipt(user_id=user_id, operation=operation, key=key,
            fingerprint=fingerprint(request), response=response.model_dump(mode="json"),
            **resource))
