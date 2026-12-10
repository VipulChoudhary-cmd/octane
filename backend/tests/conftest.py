"""Select the real database suite explicitly without changing existing tests."""

import pytest


def pytest_configure(config):
    config.addinivalue_line("markers", "postgis: requires the isolated PostgreSQL/PostGIS test database")
    config.addinivalue_line("markers", "concurrency: genuine competing independent PostgreSQL sessions/connections")


def pytest_collection_modifyitems(items):
    database_fixtures = {"station_api", "report_client", "profiles_db", "client", "reliability_api"}
    for item in items:
        if database_fixtures.intersection(item.fixturenames) or item.name == "test_postgis_image_report_round_trip_when_test_database_is_configured":
            item.add_marker(pytest.mark.postgis)
