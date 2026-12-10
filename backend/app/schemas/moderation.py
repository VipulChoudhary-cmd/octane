"""Bounded administrative actions; no arbitrary record editing."""
import uuid
from pydantic import BaseModel, ConfigDict, Field


class ModerationReason(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    reason: str = Field(min_length=5, max_length=1000)


class FuelChange(ModerationReason):
    active: bool


class FuelAddition(ModerationReason):
    fuel_type_id: uuid.UUID


class FuelSuggestionCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    fuel_type_id: uuid.UUID


class AdminPage(BaseModel):
    items: list[dict]
    limit: int
    offset: int
    has_more: bool


class ActionResult(BaseModel):
    id: uuid.UUID
    state: str
