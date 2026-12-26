import uuid
from pydantic import BaseModel, ConfigDict, Field, model_validator
from app.services.ev_charging import CONNECTORS


class CommunityCreate(BaseModel):
    model_config = ConfigDict(extra='forbid')
    submission_id: uuid.UUID
    latitude: float = Field(ge=-90,le=90,allow_inf_nan=False)
    longitude: float = Field(ge=-180,le=180,allow_inf_nan=False)
    gps_accuracy_meters: float = Field(gt=0,le=35,allow_inf_nan=False)
    fuel_type_id: uuid.UUID | None = None
    connector_code: str | None = Field(default=None,max_length=64)
    output_kw: float | None = Field(default=None,gt=0,le=2000,allow_inf_nan=False)
    connector_count: int | None = Field(default=None,ge=1,le=100,strict=True)

    @model_validator(mode='after')
    def kind(self):
        if (self.fuel_type_id is None)==(self.connector_code is None):
            raise ValueError('Choose one fuel or charging connector')
        if self.connector_code is not None and self.connector_code not in CONNECTORS:
            raise ValueError('Choose a supported connector')
        if self.fuel_type_id is not None and (self.output_kw is not None or self.connector_count is not None):
            raise ValueError('Connector fields require charging')
        return self
