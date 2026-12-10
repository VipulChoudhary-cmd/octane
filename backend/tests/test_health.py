"""Unit test for health probe and configurable spatial thresholds."""

from fastapi.testclient import TestClient
from types import SimpleNamespace
from unittest.mock import AsyncMock
import pytest
from app.main import app
from app.core.config import settings
from app.db.session import get_db

client = TestClient(app)


@pytest.fixture(autouse=True)
def health_database():
    db = SimpleNamespace(execute=AsyncMock(return_value=SimpleNamespace(scalar=lambda: '3.4')))
    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = lambda: db
    yield db
    app.dependency_overrides.clear()
    app.dependency_overrides.update(old)


@pytest.mark.parametrize('path', ['/health', '/api/v1/health'])
def test_unavailable_database_is_not_healthy(path, health_database):
    health_database.execute.side_effect = ConnectionError('offline')
    response = client.get(path)
    assert response.status_code == 503
    assert response.json()['status'] == 'degraded'
    assert response.json()['database_connected'] is False
    assert response.json()['postgis_available'] is False


def test_missing_postgis_is_not_ready(health_database):
    health_database.execute.side_effect = [None, RuntimeError('extension absent')]
    response = client.get('/api/v1/health')
    assert response.status_code == 503
    assert response.json()['database_connected'] is True
    assert response.json()['postgis_available'] is False


def test_explicit_liveness_does_not_claim_database_health(health_database):
    response = client.get('/api/v1/health?check_db=false')
    assert response.status_code == 200
    assert response.json()['status'] == 'alive'
    assert response.json()['database_connected'] is None
    health_database.execute.assert_not_awaited()


def test_root_health_returns_ok_and_thresholds():
    response = client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "healthy"
    assert data["service"] == "octane-backend"
    assert "spatial_thresholds" in data
    thresholds = data["spatial_thresholds"]
    assert thresholds["verified_distance_m"] == settings.VERIFIED_DISTANCE_M
    assert thresholds["possible_distance_m"] == settings.POSSIBLE_DISTANCE_M
    assert thresholds["duplicate_warning_distance_m"] == settings.DUPLICATE_WARNING_DISTANCE_M
    assert thresholds["max_acceptable_gps_accuracy_m"] == settings.MAX_ACCEPTABLE_GPS_ACCURACY_M


def test_effective_distance_considers_gps_accuracy():
    # Distance = 55m, GPS accuracy = 10m -> Effective = 45m (<= 50m VERIFIED)
    eff = settings.calculate_effective_distance(55.0, 10.0)
    assert eff == 45.0
    status = settings.evaluate_verification_status(55.0, 10.0)
    assert status.value == "VERIFIED"

    # Distance = 160m, GPS accuracy = 5m -> Effective = 155m (> 150m MISMATCH)
    status_mismatch = settings.evaluate_verification_status(160.0, 5.0)
    assert status_mismatch.value == "MISMATCH"

    # Distance = 100m, GPS accuracy = 5m -> Effective = 95m (POSSIBLE)
    status_possible = settings.evaluate_verification_status(100.0, 5.0)
    assert status_possible.value == "POSSIBLE"
