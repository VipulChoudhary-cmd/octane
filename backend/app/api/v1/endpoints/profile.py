"""Authenticated current-profile API."""

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, get_db
from app.models.user import User
from app.schemas.profile import ProfileResponse, ProfileUpdate

router = APIRouter()


@router.get("/me", response_model=ProfileResponse)
async def get_profile(user: User = Depends(get_current_user)) -> User:
    return user


@router.patch("/me", response_model=ProfileResponse)
async def update_profile(
    request: ProfileUpdate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> User:
    user.name = request.display_name
    await db.commit()
    await db.refresh(user)
    return user
