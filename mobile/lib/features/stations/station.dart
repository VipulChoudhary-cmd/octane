String _cacheTime(DateTime value) =>
    value.toLocal().toString().substring(0, 16);

// Public-directory exclusions also apply to old on-device station snapshots.
// Keep aligned with backend/app/reference_data/excluded_ev_ids.json.
const excludedDirectoryStationIds = <String>{
  '020470f0-e5bb-56ec-9d1d-5feb98f42dce',
  '04462661-4a29-5e9e-b29b-73663ca55353',
  '063a035b-b3bd-5e29-97db-e733355bc679',
  '0bce7201-bfd8-56c4-9b33-0734610bac7d',
  '0ead0d21-862e-5a20-a7b7-1016725cdc37',
  '12739ade-142a-5c91-9e71-068aa55f73dc',
  '144134af-b5a2-5a01-b298-732d8629f067',
  '1743742e-f022-5423-93c3-261d966a5b96',
};

String _stationName(Map<String, dynamic> json) {
  final name = (json['name'] as String?)?.trim() ?? '';
  final ev =
      json['is_ev'] == true ||
      (json['fuel_types'] as List<dynamic>? ?? []).any(
        (f) => f['category'] == 'ELECTRIC',
      );
  if (name.isEmpty || (ev && name == 'Unnamed fuel station (OpenStreetMap)')) {
    return ev ? 'Unnamed EV charging station' : 'Unnamed fuel station';
  }
  return name;
}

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
    this.administrative = false,
    this.freshness,
    this.reportedAt,
  });

  final String id;
  final String name;
  final String category;
  final FuelAvailability availability;
  final bool administrative;
  final String? freshness;
  final DateTime? reportedAt;

  factory StationFuel.fromJson(Map<String, dynamic> json) => StationFuel(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String,
    availability: fuelAvailabilityFromJson(json['availability_status']),
    administrative: json["administrative"] == true,
    freshness: json['freshness'] as String?,
    reportedAt:
        json['reported_at'] == null
            ? null
            : DateTime.parse(json['reported_at'] as String),
  );

  StationFuel copyWith({
    FuelAvailability? availability,
    bool? administrative,
    String? freshness,
    DateTime? reportedAt,
  }) => StationFuel(
    id: id,
    name: name,
    category: category,
    availability: availability ?? this.availability,
    administrative: administrative ?? this.administrative,
    freshness: freshness ?? this.freshness,
    reportedAt: reportedAt ?? this.reportedAt,
  );
}

class ChargingConnector {
  const ChargingConnector({required this.label, this.count, this.outputKw});
  final String label;
  final int? count;
  final double? outputKw;
}

class ChargingInfo {
  const ChargingInfo({
    this.connectors = const [],
    this.openingHours,
    this.access,
    this.fee,
    this.network,
    this.source,
    this.pricing,
    this.snapshotDate,
    this.sourceUpdatedAt,
    this.listedBy = const [],
    this.attributions = const [],
  });
  final List<ChargingConnector> connectors;
  final String? openingHours, access, fee, network, source;
  final String? pricing, snapshotDate, sourceUpdatedAt;
  final List<String> listedBy;
  final List<Map<String, String>> attributions;
  factory ChargingInfo.fromJson(Map<String, dynamic> json) => ChargingInfo(
    connectors: (json['connectors'] as List<dynamic>? ?? [])
        .take(32)
        .whereType<Map>()
        .map(
          (v) => ChargingConnector(
            label: v['label'] as String,
            count: (v['count'] as num?)?.toInt(),
            outputKw: (v['output_kw'] as num?)?.toDouble(),
          ),
        )
        .toList(growable: false),
    openingHours: json['opening_hours'] as String?,
    access: json['access'] as String?,
    fee: json['fee'] as String?,
    network: json['network'] as String?,
    source: json['source'] as String?,
    pricing: json['pricing'] as String?,
    snapshotDate: json['snapshot_date'] as String?,
    sourceUpdatedAt: json['source_updated_at'] as String?,
    listedBy:
        (json['listed_by'] as List<dynamic>? ?? [])
            .whereType<String>()
            .take(20)
            .toList(),
    attributions:
        (json['attributions'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .take(8)
            .map((item) => Map<String, String>.from(item))
            .toList(),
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
    this.cachedAt,
    this.isVerified,
    this.source = 'LEGACY',
    this.address = '',
    this.locality = '',
    this.hasDistance = true,
    this.isEv = false,
    this.charging,
  });

  final String id;
  final String name;
  final String brand;
  final double latitude;
  final double longitude;
  final double distanceMeters;
  final String verificationStatus;
  final DateTime? cachedAt;
  String get cacheNotice =>
      cachedAt == null
          ? ''
          : 'Offline · saved ${_cacheTime(cachedAt!)} · availability may have changed';
  final bool? isVerified;
  final String source;
  String get sourceLabel => switch (source) {
    'OSM' => 'OpenStreetMap',
    'EV_INDIA' => 'EV Charge India',
    'OCM' => 'Open Charge Map',
    _ => source.toLowerCase(),
  };
  final String address;
  final String locality;
  final bool hasDistance;
  final bool isEv;
  final ChargingInfo? charging;
  bool get verified =>
      (isVerified ?? true) &&
      (verificationStatus == 'VERIFIED' || verificationStatus == 'OFFICIAL');
  String get verificationLabel =>
      verified ? 'Verified station' : 'Unverified station';
  final List<StationFuel> fuels;

  factory FuelStation.fromJson(Map<String, dynamic> json) => FuelStation(
    cachedAt:
        json['_cached'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(json['_cached'] as int),
    id: json['id'] as String,
    name: _stationName(json),
    brand: json['brand'] as String? ?? '',
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    distanceMeters: (json['distance_m'] as num?)?.toDouble() ?? 0,
    hasDistance: json['distance_m'] != null,
    verificationStatus: json['verification_status'] as String,
    isVerified: json['is_verified'] as bool?,
    source: json['source'] as String? ?? 'LEGACY',
    isEv:
        json['is_ev'] == true ||
        (json['fuel_types'] as List<dynamic>).any(
          (f) => f['category'] == 'ELECTRIC',
        ),
    charging:
        json['charging'] is Map
            ? ChargingInfo.fromJson(
              Map<String, dynamic>.from(json['charging'] as Map),
            )
            : null,
    address: json['address'] as String? ?? '',
    locality: json['locality'] as String? ?? '',
    fuels: (json['fuel_types'] as List<dynamic>)
        .map((fuel) => StationFuel.fromJson(fuel as Map<String, dynamic>))
        .toList(growable: false),
  );

  FuelStation copyWith({
    List<StationFuel>? fuels,
    double? distanceMeters,
    bool? hasDistance,
  }) => FuelStation(
    id: id,
    cachedAt: cachedAt,
    name: name,
    brand: brand,
    latitude: latitude,
    longitude: longitude,
    distanceMeters: distanceMeters ?? this.distanceMeters,
    verificationStatus: verificationStatus,
    isVerified: isVerified,
    source: source,
    address: address,
    locality: locality,
    hasDistance: hasDistance ?? this.hasDistance,
    isEv: isEv,
    charging: charging,
    fuels: fuels ?? this.fuels,
  );
}

class NearbyStations {
  const NearbyStations({
    required this.radiusMeters,
    required this.stations,
    this.cached = false,
    this.hasMore = false,
    this.evaluatedAt,
    this.freshMinutes = 30,
    this.recentHours = 2,
    this.staleHours = 6,
    this.maxRadiusMeters = 100000,
    this.defaultRadiusMeters = 5000,
    this.coverageTotal,
    this.areaCount,
    this.clusters = const [],
    this.evCoverageTotal,
    this.evOnly = false,
  });

  final double radiusMeters;
  final List<FuelStation> stations;
  final bool cached;
  String get cacheNotice =>
      stations.every((s) => s.cachedAt == null)
          ? 'Offline · no matching cached stations'
          : 'Offline · partial results · oldest sync ${_cacheTime(stations.map((s) => s.cachedAt).whereType<DateTime>().reduce((a, b) => a.isBefore(b) ? a : b))}';
  final bool hasMore;
  final DateTime? evaluatedAt;
  final int freshMinutes, recentHours, staleHours;
  final double maxRadiusMeters, defaultRadiusMeters;
  final int? coverageTotal, areaCount;
  final int? evCoverageTotal;
  final bool evOnly;
  final List<StationCluster> clusters;

  NearbyStations withStations(List<FuelStation> value) => NearbyStations(
    radiusMeters: radiusMeters,
    stations: value,
    cached: cached,
    hasMore: hasMore,
    evaluatedAt: evaluatedAt,
    freshMinutes: freshMinutes,
    recentHours: recentHours,
    staleHours: staleHours,
    maxRadiusMeters: maxRadiusMeters,
    defaultRadiusMeters: defaultRadiusMeters,
    coverageTotal: coverageTotal,
    areaCount: areaCount,
    clusters: clusters,
    evCoverageTotal: evCoverageTotal,
    evOnly: evOnly,
  );

  factory NearbyStations.fromJson(Map<String, dynamic> json) => NearbyStations(
    radiusMeters: (json['radius_m'] as num).toDouble(),
    hasMore: json['has_more'] as bool? ?? false,
    evaluatedAt: DateTime.tryParse(json['evaluated_at'] as String? ?? ''),
    freshMinutes:
        (json['freshness_policy']?['fresh_minutes'] as num?)?.toInt() ?? 30,
    recentHours:
        (json['freshness_policy']?['recent_hours'] as num?)?.toInt() ?? 2,
    staleHours:
        (json['freshness_policy']?['stale_hours'] as num?)?.toInt() ?? 6,
    maxRadiusMeters: (json['max_radius_m'] as num?)?.toDouble() ?? 100000,
    defaultRadiusMeters: (json['default_radius_m'] as num?)?.toDouble() ?? 5000,
    coverageTotal: (json['coverage_total'] as num?)?.toInt(),
    areaCount: (json['area_count'] as num?)?.toInt(),
    evCoverageTotal: (json['ev_coverage_total'] as num?)?.toInt(),
    evOnly: json['_ev_only'] == true,
    clusters: (json['clusters'] as List<dynamic>? ?? [])
        .map((v) => StationCluster.fromJson(v as Map<String, dynamic>))
        .toList(growable: false),
    stations: (json['stations'] as List<dynamic>)
        .map((station) => FuelStation.fromJson(station as Map<String, dynamic>))
        .toList(growable: false),
  );
}

class StationCluster {
  const StationCluster({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.count,
  });
  final String id;
  final double latitude, longitude;
  final int count;
  factory StationCluster.fromJson(Map<String, dynamic> value) => StationCluster(
    id: value['id'] as String,
    latitude: (value['latitude'] as num).toDouble(),
    longitude: (value['longitude'] as num).toDouble(),
    count: (value['count'] as num).toInt(),
  );
}
