String _cacheTime(DateTime value) =>
    value.toLocal().toString().substring(0, 16);

// Public-directory exclusions also apply to old on-device station snapshots.
// Keep aligned with backend/app/reference_data/excluded_ev_ids.json.
const excludedDirectoryStationIds = <String>{
  '012b7840-0cd6-57a1-b381-18cefab0a55d',
  '01a27162-88c6-5bcb-a689-5b2af767ff89',
  '02017d1d-d847-5c95-a39c-91e2529dc07d',
  '020470f0-e5bb-56ec-9d1d-5feb98f42dce',
  '02236374-77c1-50a6-a002-085bb7953486',
  '024cb5a1-a36e-5b05-bb0b-9bcdb2f39bf8',
  '0263e79b-8c84-5ad8-8510-a59e54731aa8',
  '0299d4cd-b48c-5926-aef0-7918d2e6dc7a',
  '02a1410b-e233-5a85-b748-de66ec0b73cc',
  '02af69a2-3844-5a34-aa9b-d6decbeca6da',
  '03bb9176-92c8-5c26-a2e8-a1a617f89a59',
  '03ca67af-506e-5fde-90d3-ee0d906bbcb9',
  '043085f4-5394-5da0-b7f4-39d54617f58a',
  '04462661-4a29-5e9e-b29b-73663ca55353',
  '052e1003-9e73-5b04-9183-7ba412ad15c5',
  '05333990-18a4-573c-a15c-a4b408e6866e',
  '055de579-ebd3-5fc7-ab52-189446425572',
  '056c0102-e402-5bc6-836d-06220e31303a',
  '05842218-8489-524c-8ea1-e7b18f3cb8a8',
  '05863ef9-7bf0-50f0-be25-83b8cc3bab83',
  '05b8cf17-add6-54ae-8a22-886c63e1cd4d',
  '05e789db-0355-5e7f-b012-68265952a050',
  '05f09352-3cd9-543f-a370-e84eade9cbf0',
  '063a035b-b3bd-5e29-97db-e733355bc679',
  '0657c9d1-bbce-5ac4-8bc1-819d9d74af65',
  '0658c772-dfe9-59a8-9587-330ccb1ab3d7',
  '06a82d35-d4e1-5c61-8e8c-bbded6a64a2b',
  '0724ad0c-5ac3-5730-840e-d39c28a16c02',
  '0731e1d8-3618-5369-8ae5-f7771adb74bc',
  '073b39bf-0521-5358-b80a-17dbb61b55bf',
  '07474f7f-ca89-5dc1-bacd-bfdfe51a1c54',
  '0789b13f-8655-5ac0-9c37-ded3b2337b21',
  '086619ba-ec40-54b3-becf-77413acf4005',
  '08814533-a625-5cb2-b480-f807f491f79c',
  '08a5776f-8c35-511a-b6de-fbc075bb6e1d',
  '08bf7050-ebaa-55e0-b6fc-e14c737356bc',
  '096b473b-c8ee-518d-910e-1089704b9a0e',
  '0985a839-01e1-565c-becc-701df84f4c4c',
  '09871817-3766-54f2-9a1b-c29ab47cfe74',
  '098da9eb-1b98-5085-8c68-70d94608c308',
  '0a89b3b6-072d-57e7-805c-323feab9cf8e',
  '0ad16222-be4d-567b-bf3d-b52cdf5b1f3e',
  '0b11475d-74a2-57e2-b98a-74a336ac3b32',
  '0b329cf2-fc11-52f3-8d4a-42bae4e5db56',
  '0b673f63-c851-56ec-8ff3-35d69118ac08',
  '0bcb6f6e-b521-56d9-90de-5619db44823a',
  '0bce7201-bfd8-56c4-9b33-0734610bac7d',
  '0ce45850-b005-5577-a5a9-cffdeef21dfe',
  '0d3182e8-9fe5-5055-b932-19eba48d5917',
  '0d5646d3-278b-5072-998a-d81120056516',
  '0e468b3c-54d3-5833-a1e7-b73375f36cf2',
  '0e9339fc-e5a1-5a7a-b86e-6661dc579fab',
  '0ead0d21-862e-5a20-a7b7-1016725cdc37',
  '0efdfae1-c76a-5130-b699-2da958a00ad6',
  '0f9bb24b-557f-5d65-a5ce-2ed28a944dd0',
  '0ff27665-d2c8-5fd6-ab95-828041937428',
  '10570527-041f-5ca9-8531-d218adc6aae3',
  '107e8852-816f-53d4-b23a-ea1e5fafafca',
  '10a5f1fc-b8f7-5b67-9b2d-bdf6a491bf78',
  '10c470a9-9824-5474-b14c-af7d244e5ee2',
  '118a65ca-16f7-5232-8109-3dd3cd4c68fb',
  '11d537a7-7d2f-58bd-a938-92098351ca62',
  '122a7897-8a61-55d5-8b44-36f45dead006',
  '1259578b-76d1-502b-ae7f-e97abfbde77f',
  '12739ade-142a-5c91-9e71-068aa55f73dc',
  '129ab8b4-dde2-5f74-a2a3-d1131b183bb6',
  '1314cc53-82e4-51de-9fe9-533430fa0ee2',
  '135bbfdb-3492-5a70-a598-f66414926f68',
  '13be3742-a298-563f-914d-e7de6ef5f024',
  '13d6af2e-898e-5f53-baa9-5e650919129f',
  '13d95d1b-f781-5367-b093-53e6a8b1dc52',
  '13fd4335-2180-563d-9eec-3a117f741196',
  '144134af-b5a2-5a01-b298-732d8629f067',
  '14d4d733-16d5-5352-b5ec-1629f21e5d9c',
  '16a5fa3b-304a-5716-a7e3-74ab3bf8787f',
  '16aa2f33-2ee1-5ba3-8226-f6046914f42b',
  '16ca843e-8a56-5bcd-bc4a-05db7415be26',
  '170cfbfe-2005-5a5a-858e-b1356f0ec297',
  '171ccfc8-5264-51a1-8766-dd7b0f292758',
  '17277a0b-9b74-54c0-9ff0-7132f32c8289',
  '1743742e-f022-5423-93c3-261d966a5b96',
  '179470a2-c253-5bdf-9332-e5d89b5442ec',
  '1808d8b3-4bed-53f2-ae2f-c43315a25726',
  '18612514-b6bf-5183-af02-f06f4f81bac2',
  '18e96727-d8a2-5a88-9eff-37a70de8d649',
  '19e4325c-18b1-507f-bb23-c794e63ebe28',
  '19e6e86e-f7fa-5058-a1c1-3b25e5585e58',
  '1a0dbcbc-77a3-5ac8-80e7-cd889a3262df',
  '1a615d39-347c-5b95-a81f-b367dd30de66',
  '1a63d20c-b241-501d-9e66-ecb3210eb3ec',
  '1ab5fffa-3726-592d-b801-4357485d11aa',
  '1b1306b8-6951-56d3-9710-77488a7b2129',
  '1c2a935f-5366-56b8-aa87-7cba97756bd8',
  '1c8a1ea6-28b3-5ead-8af9-649953d72297',
  '1cf31e31-9d2b-58ab-a4f7-677361ee55fa',
  '1d0a3baf-1fab-5921-803b-f58c49d73b82',
  '1d519192-fb0c-527b-91a6-d53742805644',
  '1d853b18-13e7-5960-9f2d-60a9fb709429',
  '1e400f84-31f9-5f58-b350-ed7155c9726b',
  '1e46bf1d-6e02-55f1-ab6f-6a180b55c12f',
  '1e53aa0b-193c-5498-91d8-8832e6b05a04',
  '1ee0ce0c-77c3-5dea-8998-d8afc35dc8c7',
  '1efd5e52-52e8-5b0a-85f2-b9027ea7c427',
  '1f4e1e57-4834-547f-a3c3-369e6adbff24',
  '1f972d2d-e91a-5835-aae2-4bae56408bf0',
  '20067088-8f8d-54e9-a345-a58312afc113',
  '202a072d-693e-5888-a07d-52e7594dfc1a',
  '215a33f6-bd76-5d23-a4a4-409f072b54f8',
  '2184531d-d76b-5ecf-8cae-0e1014ca01e7',
  '21ccdacb-7b3e-5121-bfd4-e4faa025c271',
  '21da1344-1502-58c4-975d-8686bca7549e',
  '21e8ce51-4d45-515a-b599-3b64182d0775',
  '220e51c9-dac2-5d4a-8e07-21800a4afccf',
  '226c2e0c-9bd3-57e6-8c92-9f627e03b15a',
  '22b1a6c1-45c7-5ff5-9653-4a712522a304',
  '231b8ab1-f0c0-5e5e-b20c-f62abc925032',
  '2321b713-2c2f-5c5e-aa9c-84c41d311005',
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
