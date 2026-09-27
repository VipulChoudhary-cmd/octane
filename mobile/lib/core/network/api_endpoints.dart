/// Centralized API endpoint routes matching FastAPI backend.
class ApiEndpoints {
  // Health
  static const String health = "/health";

  // Fuel Types
  static const String fuelTypes = "/fuel-types";

  // Fuel Stations
  static const String stations = "/stations";
  static const String nearbyStations = "/stations/nearby";
  static const String checkDuplicate = "/stations/check-duplicate";
  static String stationDetails(String id) => "/stations/$id";
  static String stationAvailability(String id) => "/stations/$id/availability";
  static String stationHistory(String id) => "/stations/$id/history";

  // Reports
  static const String submitAvailability = "/reports/availability";
  static String reportDetails(String id) => "/reports/$id";

  // Images & Evidence
  static String reportImages(String reportId) => "/reports/$reportId/images";
  static String stationImages(String stationId) =>
      "/stations/$stationId/images";
  static String image(String imageId) => "/images/$imageId";

  // Auth & Profile
  static const String syncProfile = "/auth/sync-profile";
  static const String userMe = "/users/me";
}
