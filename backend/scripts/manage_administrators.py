"""Trusted local database CLI. Never grant roles from JWT/user metadata."""
import argparse
import asyncio
import uuid
from sqlalchemy import select
from app.db.session import AsyncSessionLocal
from app.models import User
from app.services.moderation import audit


async def run(args):
    async with AsyncSessionLocal() as db:
        if args.action == "list":
            users = (await db.scalars(select(User).order_by(User.created_at, User.id))).all()
            for user in users:
                print(f"{user.id} | subject={user.supabase_user_id} | {user.role} | linked={user.supabase_user_id is not None}")
            return
        if args.user_id is None:
            raise ValueError("--user-id UUID explicitly selecting an existing account is required")
        from app.services.contribution_reliability import transaction_lock
        await transaction_lock(db, "administrator-roles")
        user = await db.scalar(select(User).where(User.id == args.user_id).with_for_update())
        if user is None:
            raise ValueError("Account not found")
        if args.action == "show":
            print(f"{user.id} | {user.role}")
            return
        if not args.reason or len(args.reason.strip()) < 5 or len(args.reason.strip()) > 1000:
            raise ValueError("--reason must contain 5–1000 characters")
        if args.action == "grant" and user.supabase_user_id is None:
            raise ValueError("Only an existing Supabase-linked account can be granted access")
        if user.suspended and args.action == "grant":
            raise ValueError("Reactivate account before granting administrator")
        if args.action == "revoke" and user.role == "ADMIN" and not user.suspended:
            other = await db.scalar(select(User.id).where(User.role == "ADMIN",
                User.suspended.is_(False), User.id != user.id, User.supabase_user_id.is_not(None)).limit(1))
            if other is None:
                raise ValueError("Cannot revoke the last active administrator")
        previous = user.role
        user.role = "ADMIN" if args.action == "grant" else "USER"
        audit(db, None, "ROLE_CHANGE", "USER", user.id, {"role": previous}, {"role": user.role}, args.reason.strip(), source="LOCAL_CLI")
        await db.commit()
        print(f"{user.id} | {previous} -> {user.role}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["list", "show", "grant", "revoke"])
    parser.add_argument("--user-id", type=uuid.UUID)
    parser.add_argument("--reason")
    try:
        asyncio.run(run(parser.parse_args()))
    except ValueError as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
