import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/vehicles/trip_cost.dart' show EnergyRate;

class TripStation {
  const TripStation({
    required this.id,
    required this.name,
    required this.brand,
    required this.address,
    required this.point,
    required this.isFuel,
    required this.isEv,
    required this.routeFraction,
    required this.offsetMeters,
    required this.source,
    this.fuelCategories = const [],
    this.connectorCodes = const [],
    this.chargingPrice,
  });
  final String id, name, brand, address, source;
  final LatLng point;
  final bool isFuel, isEv;
  final List<String> fuelCategories, connectorCodes;
  final EnergyRate? chargingPrice;
  final double routeFraction, offsetMeters;
  String get kind =>
      isFuel && isEv
          ? 'Fuel + EV charging'
          : isEv
          ? 'EV charging'
          : 'Fuel station';
  String get markerColor =>
      isFuel && isEv
          ? '#00796B'
          : isEv
          ? '#7B1FA2'
          : '#E65100';
  factory TripStation.fromJson(dynamic json) {
    if (json is! Map ||
        json['id'] is! String ||
        (json['id'] as String).isEmpty ||
        (json['id'] as String).length > 64 ||
        json['name'] is! String ||
        (json['name'] as String).isEmpty ||
        (json['name'] as String).runes.length > 255 ||
        json['is_ev'] is! bool ||
        json['is_fuel'] is! bool ||
        (json['is_ev'] != true && json['is_fuel'] != true)) {
      throw const FormatException('Invalid trip station');
    }
    double number(String key, double min, double max) {
      final value = json[key];
      if (value is! num || !value.isFinite || value < min || value > max)
        throw const FormatException('Invalid trip station position');
      return value.toDouble();
    }

    String label(String key, int max) {
      final value = json[key] ?? '';
      if (value is! String || value.runes.length > max)
        throw const FormatException('Invalid trip station label');
      return value;
    }

    return TripStation(
      id: json['id'] as String,
      name: json['name'] as String,
      brand: label('brand', 128),
      address: label('address', 240),
      point: LatLng(
        number('latitude', -90, 90),
        number('longitude', -180, 180),
      ),
      isFuel: json['is_fuel'] as bool,
      isEv: json['is_ev'] as bool,
      routeFraction: number('route_fraction', 0, 1),
      offsetMeters: number('offset_m', 0, 1000.1),
      source: label('source', 32),
      fuelCategories: _codes(json['fuel_categories'], 5),
      connectorCodes: _codes(json['connector_codes'], 40),
      chargingPrice: EnergyRate.station(json['charging_price']),
    );
  }

  static List<String> _codes(dynamic value, int maximum) {
    if (value == null) return const [];
    if (value is! List ||
        value.length > maximum ||
        value.any((v) => v is! String || v.length > 64)) {
      throw const FormatException('Invalid station compatibility');
    }
    return List<String>.unmodifiable(value);
  }
}

class RouteStationSnapshot {
  const RouteStationSnapshot({
    this.available = false,
    this.items = const [],
    this.totalCount = 0,
    this.truncated = false,
  });
  final bool available, truncated;
  final List<TripStation> items;
  final int totalCount;
  // Malformed or absent optional metadata never prevents turn-by-turn guidance.
  static RouteStationSnapshot parse(dynamic json, String destinationId) {
    try {
      if (json is! Map || json['available'] != true)
        return const RouteStationSnapshot();
      final raw = json['items'];
      final count = json['total_count'];
      if (raw is! List ||
          raw.length > 2000 ||
          count is! int ||
          count < raw.length ||
          count > 10000000 ||
          json['truncated'] is! bool ||
          json['corridor_m'] != 1000)
        return const RouteStationSnapshot();
      final ids = <String>{};
      final items = <TripStation>[];
      for (final row in raw) {
        final station = TripStation.fromJson(row);
        if (station.id == destinationId ||
            excludedDirectoryStationIds.contains(station.id) ||
            !ids.add(station.id))
          continue;
        items.add(station);
      }
      items.sort((a, b) {
        final order = a.routeFraction.compareTo(b.routeFraction);
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
      return RouteStationSnapshot(
        available: true,
        items: List.unmodifiable(items),
        totalCount: count,
        truncated: json['truncated'] as bool,
      );
    } on FormatException {
      return const RouteStationSnapshot();
    }
  }
}
