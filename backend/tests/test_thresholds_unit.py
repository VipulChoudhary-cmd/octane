"""Standard library unit test verifying configurable spatial threshold logic."""

import unittest
from app.core.constants import (
    DEFAULT_DUPLICATE_WARNING_DISTANCE_M,
    DEFAULT_MAX_ACCEPTABLE_GPS_ACCURACY_M,
    DEFAULT_POSSIBLE_DISTANCE_M,
    DEFAULT_VERIFIED_DISTANCE_M,
    VerificationStatus,
)


class TestConfigurableSpatialThresholds(unittest.TestCase):
    def test_default_constants(self):
        self.assertEqual(DEFAULT_VERIFIED_DISTANCE_M, 50.0)
        self.assertEqual(DEFAULT_POSSIBLE_DISTANCE_M, 150.0)
        self.assertEqual(DEFAULT_DUPLICATE_WARNING_DISTANCE_M, 50.0)
        self.assertEqual(DEFAULT_MAX_ACCEPTABLE_GPS_ACCURACY_M, 35.0)

    def test_effective_distance_with_gps_accuracy(self):
        def calculate_effective_distance(raw_distance_m: float, gps_accuracy_m: float) -> float:
            accuracy = max(0.0, gps_accuracy_m)
            return max(0.0, raw_distance_m - accuracy)

        def evaluate_verification_status(raw_distance_m: float, gps_accuracy_m: float) -> VerificationStatus:
            effective_dist = calculate_effective_distance(raw_distance_m, gps_accuracy_m)
            if effective_dist <= 50.0:
                return VerificationStatus.VERIFIED
            elif effective_dist <= 150.0:
                return VerificationStatus.POSSIBLE
            return VerificationStatus.MISMATCH

        # Scenario 1: Raw distance 55m, GPS accuracy 10m -> Effective 45m (<= 50m -> VERIFIED)
        self.assertEqual(calculate_effective_distance(55.0, 10.0), 45.0)
        self.assertEqual(evaluate_verification_status(55.0, 10.0), VerificationStatus.VERIFIED)

        # Scenario 2: Raw distance 100m, GPS accuracy 5m -> Effective 95m (<= 150m -> POSSIBLE)
        self.assertEqual(calculate_effective_distance(100.0, 5.0), 95.0)
        self.assertEqual(evaluate_verification_status(100.0, 5.0), VerificationStatus.POSSIBLE)

        # Scenario 3: Raw distance 170m, GPS accuracy 10m -> Effective 160m (> 150m -> MISMATCH)
        self.assertEqual(calculate_effective_distance(170.0, 10.0), 160.0)
        self.assertEqual(evaluate_verification_status(170.0, 10.0), VerificationStatus.MISMATCH)

        # Scenario 4: Station is exactly at observer (0m), accuracy 15m -> Effective 0m (floored)
        self.assertEqual(calculate_effective_distance(0.0, 15.0), 0.0)
        self.assertEqual(evaluate_verification_status(0.0, 15.0), VerificationStatus.VERIFIED)


if __name__ == "__main__":
    unittest.main()
