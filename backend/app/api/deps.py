"""FastAPI dependency injection utilities."""

from typing import AsyncGenerator
from fastapi import Depends
from sqlalchemy.ext.asyncio import AsyncSession
from app.db.session import get_db

# Re-export get_db for convenient dependency injection
__all__ = ["get_db"]
