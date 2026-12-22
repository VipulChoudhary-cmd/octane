import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String energyLabel(String value) => switch (value) {
  'PETROL' => 'Petrol',
  'DIESEL' => 'Diesel',
  'CNG' => 'CNG',
  'ELECTRIC' => 'Electric',
  _ => value,
};
String energyUnit(String value) =>
    value == 'ELECTRIC'
        ? 'kWh'
        : value == 'CNG'
        ? 'kg'
        : 'litre';

class VehicleSpec {
  const VehicleSpec({
    required this.id,
    required this.make,
    required this.model,
    required this.variant,
    required this.category,
    required this.energy,
    required this.supportedFuels,
    required this.connectors,
    required this.rangeKm,
    required this.efficiency,
    required this.source,
    required this.edition,
  });
  final String id, make, model, variant, category, energy, source, edition;
  final List<String> supportedFuels, connectors;
  final double rangeKm, efficiency;
  bool get electric => energy == 'ELECTRIC';
  String get title => '$make $model';
  factory VehicleSpec.fromJson(Map<String, dynamic> j) => VehicleSpec(
    id: j['id'] as String,
    make: j['make'] as String,
    model: j['model'] as String,
    variant: j['variant'] as String,
    category: j['category'] as String,
    energy: j['energy'] as String,
    supportedFuels: List<String>.from(j['supported_fuels'] as List),
    connectors: List<String>.from(j['connectors'] as List),
    rangeKm: (j['range_km'] as num).toDouble(),
    efficiency: (j['efficiency'] as num).toDouble(),
    source: j['source'] as String,
    edition: j['edition'] as String,
  );
}

final vehicleCatalogueProvider = FutureProvider<List<VehicleSpec>>((ref) async {
  final data =
      jsonDecode(await rootBundle.loadString('assets/vehicles/india.json'))
          as Map;
  return List.unmodifiable(
    (data['vehicles'] as List).map(
      (v) => VehicleSpec.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
  );
});

class SavedVehicle {
  const SavedVehicle({
    required this.id,
    required this.specId,
    required this.rangeKm,
    required this.efficiency,
    this.nickname = '',
  });
  final String id, specId, nickname;
  final double rangeKm, efficiency;
  Map<String, dynamic> toJson() => {
    'id': id,
    'spec_id': specId,
    'nickname': nickname,
    'range_km': rangeKm,
    'efficiency': efficiency,
  };
  factory SavedVehicle.fromJson(Map<String, dynamic> j) {
    final range = j['range_km'], efficiency = j['efficiency'];
    if (j['id'] is! String ||
        j['spec_id'] is! String ||
        j['nickname'] is! String ||
        (j['id'] as String).length > 64 ||
        (j['spec_id'] as String).length > 160 ||
        (j['nickname'] as String).length > 60 ||
        range is! num ||
        !range.isFinite ||
        range < 10 ||
        range > 2000 ||
        efficiency is! num ||
        !efficiency.isFinite ||
        efficiency <= 0 ||
        efficiency > 100) {
      throw const FormatException('Invalid vehicle profile');
    }
    return SavedVehicle(
      id: j['id'] as String,
      specId: j['spec_id'] as String,
      nickname: j['nickname'] as String,
      rangeKm: range.toDouble(),
      efficiency: efficiency.toDouble(),
    );
  }
}

VehicleSpec? findVehicleSpec(List<VehicleSpec> catalogue, String id) {
  for (final spec in catalogue) {
    if (spec.id == id) return spec;
  }
  return null;
}
