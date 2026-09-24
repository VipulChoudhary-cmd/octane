"""Unit test for health probe and configurable spatial thresholds."""

from fastapi.testclient import TestClient
from app.main import app
from app.core.config import settings

client = TestClient(app)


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
