"""FastAPI dependency injection utilities."""

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession
from app.db.session import get_db
from app.core.auth import validate_access_token
from app.models.user import User
from app.services.profiles import resolve_profile
from sqlalchemy import select

bearer = HTTPBearer(auto_error=False)


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    db: AsyncSession = Depends(get_db),
) -> User:
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise HTTPException(
            status_code=401, detail="Authentication required",
            headers={"WWW-Authenticate": "Bearer"},
        )
    claims = await validate_access_token(credentials.credentials)
    user = await resolve_profile(db, claims)
    if getattr(user, "suspended", False) is True:
        raise HTTPException(403, "Account suspended")
    return user

# Re-export get_db for convenient dependency injection
async def get_administrator(user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)) -> User:
    # Fresh trusted role check; share lock serializes an in-flight action with
    # explicit role revocation. JWT metadata never supplies this role.
    administrator = await db.scalar(select(User).where(User.id == user.id)
        .with_for_update(read=True).execution_options(populate_existing=True))
    if administrator is None or administrator.role != "ADMIN" or administrator.suspended:
        raise HTTPException(403, "Administrator access required")
    return administrator


__all__ = ["get_db", "get_current_user", "get_administrator"]
