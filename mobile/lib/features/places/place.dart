import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.id,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.kind,
    required this.source,
  });
  final String id, name, address, kind, source;
  final double latitude, longitude;
  LatLng get point => LatLng(latitude, longitude);
  double get zoom =>
      kind == 'State'
          ? 6.5
          : kind == 'District'
          ? 9
          : kind == 'Place'
          ? 12
          : 15;
  factory PlaceSuggestion.fromJson(Map<String, dynamic> j) {
    String label(String key, int max) {
      final v = j[key];
      if (v is! String || v.isEmpty || v.runes.length > max)
        throw const FormatException('Invalid place label');
      return v;
    }

    final lat = j['latitude'], lon = j['longitude'];
    if (lat is! num ||
        lon is! num ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat < 15.6 ||
        lat > 22.1 ||
        lon < 72.6 ||
        lon > 80.95) {
      throw const FormatException('Invalid place position');
    }
    return PlaceSuggestion(
      id: label('id', 80),
      name: label('name', 180),
      address: label('address', 320),
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      kind: label('kind', 40),
      source: label('source', 40),
    );
  }
}

String placeQuery(String text) =>
    text.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

class OfflinePlaceIndex {
  OfflinePlaceIndex(List<dynamic> data)
    : rows = data.map((dynamic r) => List<dynamic>.from(r as List)).toList() {
    keys = rows
        .map(
          (r) =>
              placeQuery('${r[1]} ${(r[2] as List).join(' ')} ${r[3]} ${r[6]}'),
        )
        .toList(growable: false);
  }
  final List<List<dynamic>> rows;
  late final List<String> keys;
  List<PlaceSuggestion> search(String query) {
    final q = placeQuery(query);
    if (q.length < 2) return const [];
    final words = q.split(' ');
    final matches = <int>[];
    for (var i = 0; i < rows.length; i++) {
      if (words.every(keys[i].contains)) matches.add(i);
    }
    int rank(List<dynamic> r) =>
        placeQuery(r[1] as String) == q
            ? 0
            : placeQuery(r[1] as String).startsWith(q)
            ? 1
            : 2;
    matches.sort((a, b) {
      final order = rank(rows[a]).compareTo(rank(rows[b]));
      if (order != 0) return order;
      return (rows[b][7] as num).compareTo(rows[a][7] as num);
    });
    final result = <PlaceSuggestion>[];
    for (final i in matches) {
      final r = rows[i];
      final lat = (r[4] as num).toDouble(), lon = (r[5] as num).toDouble();
      if (result.any(
        (p) =>
            p.name == r[1] &&
            (p.latitude - lat).abs() + (p.longitude - lon).abs() < .001,
      ))
        continue;
      result.add(
        PlaceSuggestion(
          id:
              (r[0] as String).startsWith('osm:')
                  ? r[0] as String
                  : 'gn:${r[0]}',
          name: r[1] as String,
          address: [
            if ((r[3] as String).isNotEmpty) r[3],
            'Maharashtra',
            'India',
          ].join(', '),
          latitude: lat,
          longitude: lon,
          kind: r[6] as String,
          source:
              (r[0] as String).startsWith('osm:')
                  ? 'OpenStreetMap'
                  : 'GeoNames',
        ),
      );
      if (result.length == 8) break;
    }
    return List.unmodifiable(result);
  }
}

OfflinePlaceIndex _parseIndex(List<String> raw) => OfflinePlaceIndex([
  for (final text in raw) ...((jsonDecode(text) as Map)['items'] as List),
]);
final offlinePlaceIndexProvider = FutureProvider<OfflinePlaceIndex>(
  (ref) async => compute(
    _parseIndex,
    await Future.wait([
      rootBundle.loadString('assets/places/maharashtra.json'),
      rootBundle.loadString('assets/places/maharashtra_osm.json'),
    ]),
  ),
);

// A browsing target is deliberately separate from the device's real GPS fix.
final selectedMapPlaceProvider = StateProvider<PlaceSuggestion?>((ref) => null);

enum PlaceAction { map, nearby, trip }

class PlaceChoice {
  const PlaceChoice(this.place, this.action);
  final PlaceSuggestion place;
  final PlaceAction action;
}
