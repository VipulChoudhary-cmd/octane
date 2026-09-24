/// Foundational contract for local storage and future Drift / SQLite offline sync.
abstract class LocalStorage {
  Future<void> init();
  Future<void> cacheStation(String stationId, Map<String, dynamic> data);
  Future<Map<String, dynamic>?> getCachedStation(String stationId);
  Future<void> queuePendingReport(Map<String, dynamic> reportData);
  Future<List<Map<String, dynamic>>> getPendingReports();
  Future<void> clearSyncedReport(String tempId);
}

/// Baseline in-memory/mock storage for Phase 1.
class InMemoryLocalStorage implements LocalStorage {
  final Map<String, Map<String, dynamic>> _stationCache = {};
  final List<Map<String, dynamic>> _pendingQueue = [];

  @override
  Future<void> init() async {}

  @override
  Future<void> cacheStation(String stationId, Map<String, dynamic> data) async {
    _stationCache[stationId] = data;
  }

  @override
  Future<Map<String, dynamic>?> getCachedStation(String stationId) async {
    return _stationCache[stationId];
  }

  @override
  Future<void> queuePendingReport(Map<String, dynamic> reportData) async {
    _pendingQueue.add(reportData);
  }

  @override
  Future<List<Map<String, dynamic>>> getPendingReports() async {
    return List.unmodifiable(_pendingQueue);
  }

  @override
  Future<void> clearSyncedReport(String tempId) async {
    _pendingQueue.removeWhere((item) => item['temp_id'] == tempId);
  }
}
