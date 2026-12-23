from pydantic import BaseModel, ConfigDict, Field, field_validator


class PlaceSearchRequest(BaseModel):
    model_config = ConfigDict(extra='forbid')
    query: str = Field(min_length=3, max_length=160)

    @field_validator('query')
    @classmethod
    def clean_query(cls, value):
        value = ' '.join(''.join(c for c in value if c.isprintable()).split())
        if len(value) < 3 or not any(c.isalnum() for c in value):
            raise ValueError('Enter at least three characters')
        return value


class PlaceSuggestion(BaseModel):
    id: str = Field(max_length=80)
    name: str = Field(min_length=1, max_length=180)
    address: str = Field(max_length=320)
    latitude: float = Field(ge=15.60, le=22.10, allow_inf_nan=False)
    longitude: float = Field(ge=72.60, le=80.95, allow_inf_nan=False)
    kind: str = Field(max_length=40)
    source: str = Field(max_length=40)


class PlaceSearchResponse(BaseModel):
    items: list[PlaceSuggestion] = Field(default_factory=list, max_length=8)
    status: str = Field(max_length=24)
    retry_after_seconds: int = Field(default=0, ge=0, le=3600)
