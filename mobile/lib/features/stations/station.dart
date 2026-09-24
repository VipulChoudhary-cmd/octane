enum FuelAvailability { available, unavailable, limited, unknown }

FuelAvailability fuelAvailabilityFromJson(Object? value) {
  switch (value) {
    case 'AVAILABLE':
      return FuelAvailability.available;
    case 'UNAVAILABLE':
      return FuelAvailability.unavailable;
    case 'LIMITED':
      return FuelAvailability.limited;
    default:
      return FuelAvailability.unknown;
  }
}

class StationFuel {
  const StationFuel({
    required this.id,
    required this.name,
    required this.category,
    required this.availability,
    this.freshness,
    this.reportedAt,
  });

  final String id;
  final String name;
  final String category;
  final FuelAvailability availability;
  final String? freshness;
  final DateTime? reportedAt;

  factory StationFuel.fromJson(Map<String, dynamic> json) => StationFuel(
        id: json['id'] as String,
        name: json['name'] as String,
        category: json['category'] as String,
        availability: fuelAvailabilityFromJson(json['availability_status']),
        freshness: json['freshness'] as String?,
        reportedAt: json['reported_at'] == null
            ? null
            : DateTime.parse(json['reported_at'] as String),
      );

  StationFuel copyWith({FuelAvailability? availability, String? freshness, DateTime? reportedAt}) =>
      StationFuel(
        id: id,
        name: name,
        category: category,
        availability: availability ?? this.availability,
        freshness: freshness ?? this.freshness,
        reportedAt: reportedAt ?? this.reportedAt,
      );
}

class FuelStation {
  const FuelStation({
    required this.id,
    required this.name,
    required this.brand,
    required this.latitude,
    required this.longitude,
    required this.distanceMeters,
    required this.verificationStatus,
    required this.fuels,
  });

  final String id;
  final String name;
  final String brand;
  final double latitude;
  final double longitude;
  final double distanceMeters;
  final String verificationStatus;
  final List<StationFuel> fuels;

  factory FuelStation.fromJson(Map<String, dynamic> json) => FuelStation(
        id: json['id'] as String,
        name: json['name'] as String,
        brand: json['brand'] as String,
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        distanceMeters: (json['distance_m'] as num).toDouble(),
        verificationStatus: json['verification_status'] as String,
        fuels: (json['fuel_types'] as List<dynamic>)
            .map((fuel) => StationFuel.fromJson(fuel as Map<String, dynamic>))
            .toList(growable: false),
      );

  FuelStation copyWith({List<StationFuel>? fuels}) => FuelStation(
        id: id,
        name: name,
        brand: brand,
        latitude: latitude,
        longitude: longitude,
        distanceMeters: distanceMeters,
        verificationStatus: verificationStatus,
        fuels: fuels ?? this.fuels,
      );
}

class NearbyStations {
  const NearbyStations({required this.radiusMeters, required this.stations});

  final double radiusMeters;
  final List<FuelStation> stations;

  factory NearbyStations.fromJson(Map<String, dynamic> json) => NearbyStations(
        radiusMeters: (json['radius_m'] as num).toDouble(),
        stations: (json['stations'] as List<dynamic>)
            .map((station) => FuelStation.fromJson(station as Map<String, dynamic>))
            .toList(growable: false),
      );
}
