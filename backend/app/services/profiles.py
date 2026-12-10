"""Map a verified Supabase subject to one independent local profile."""

import uuid

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.user import User


async def resolve_profile(db: AsyncSession, claims: dict) -> User:
    subject = uuid.UUID(claims["sub"])
    user = await db.scalar(select(User).where(User.supabase_user_id == subject))
    email = claims["email"].strip()
    try:
        if user is None:
            metadata = claims.get("user_metadata")
            name = metadata.get("display_name") if isinstance(metadata, dict) else None
            name = name.strip()[:255] if isinstance(name, str) else ""
            # The unique subject constraint handles concurrent first requests.
            # An email conflict deliberately does not claim an older profile.
            await db.execute(
                insert(User).values(
                    id=uuid.uuid4(), supabase_user_id=subject, email=email,
                    name=name or email.split("@")[0], role="USER",
                ).on_conflict_do_nothing(index_elements=[User.supabase_user_id])
            )
            user = await db.scalar(select(User).where(User.supabase_user_id == subject))
        elif user.email != email:
            user.email = email
        await db.commit()
    except IntegrityError as error:
        await db.rollback()
        # Concurrent identical inserts may hit the email index before PostgreSQL
        # resolves the subject-index ON CONFLICT. Only reuse the winner for the
        # same verified subject and email; never link a profile by email alone.
        user = await db.scalar(select(User).where(User.supabase_user_id == subject))
        if user is None or user.email != email:
            raise HTTPException(status_code=409, detail="Profile email conflicts with an existing account") from error
    if user is None:
        raise HTTPException(status_code=503, detail="Could not resolve user profile")
    return user
