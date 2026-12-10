"""FastAPI dependency injection utilities."""

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession
from app.db.session import get_db
from app.core.auth import validate_access_token
from app.models.user import User
from app.services.profiles import resolve_profile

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
    return await resolve_profile(db, claims)

# Re-export get_db for convenient dependency injection
__all__ = ["get_db", "get_current_user"]
