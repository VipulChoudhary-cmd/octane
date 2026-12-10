import 'dart:convert';
import 'package:uuid/uuid.dart';

/// One form owns one intent. The exact validated request is frozen on timeout.
class SubmissionIntent {
  String? _payload, _key;
  String keyFor(Map<String, dynamic> payload) {
    final normalized = Map<String, dynamic>.from(payload);
    for (final field in ['fuel_type_ids', 'confirmed_distinct_station_ids']) {
      if (normalized[field] is List) {
        normalized[field] = [...normalized[field] as List]..sort();
      }
    }
    final sorted = Map.fromEntries(
      normalized.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    final encoded = jsonEncode(sorted);
    if (_payload != encoded) {
      _payload = encoded;
      _key = const Uuid().v4();
    }
    return _key!;
  }

  void reset() {
    _payload = null;
    _key = null;
  }
}
