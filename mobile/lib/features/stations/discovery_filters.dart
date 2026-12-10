class DiscoveryFilters {
  const DiscoveryFilters({
    this.query = '',
    this.fuelIds = const [],
    this.availability,
    this.verification = 'ALL',
    this.radiusMeters = 5000,
  });
  final String query;
  final List<String> fuelIds;
  final String? availability;
  final String verification;
  final double radiusMeters;
  bool get restricted =>
      query.trim().isNotEmpty ||
      fuelIds.isNotEmpty ||
      availability != null ||
      verification != 'ALL';

  DiscoveryFilters copyWith({
    String? query,
    List<String>? fuelIds,
    String? availability,
    bool clearAvailability = false,
    String? verification,
    double? radiusMeters,
  }) => DiscoveryFilters(
    query: query ?? this.query,
    fuelIds: fuelIds ?? this.fuelIds,
    availability: clearAvailability ? null : availability ?? this.availability,
    verification: verification ?? this.verification,
    radiusMeters: radiusMeters ?? this.radiusMeters,
  );

  Map<String, dynamic> toQuery() => {
    'radius_m': radiusMeters,
    'q': query.trim(),
    'sort': 'distance',
    'limit': 100,
    if (fuelIds.isNotEmpty) 'fuel_type_ids': fuelIds,
    if (availability != null) 'availability_status': availability,
    'verification': verification,
  };
}
