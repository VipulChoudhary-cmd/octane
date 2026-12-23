import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/directions/trip_station.dart';
import 'package:octane/features/vehicles/trip_energy.dart';
import 'package:octane/features/vehicles/vehicle.dart';

class EnergyRate {
  const EnergyRate({
    required this.amount,
    required this.low,
    required this.high,
    required this.source,
    required this.area,
    required this.day,
    required this.url,
    this.basis = 'assumption',
  });
  final double amount, low, high;
  final String source, area, day, url, basis;
  bool get estimated => basis != 'station_tariff' && basis != 'manual';
  String get label => switch (basis) {
    'station_tariff' => 'Published site tariff',
    'published_reference' => 'Estimated rate · published area reference',
    'manual' => 'Your price override',
    _ => 'Estimated rate · planning assumption',
  };
  static EnergyRate? station(dynamic raw) {
    try {
      if (raw is! Map) return null;
      final low = validAmount(raw['low'], zero: true),
          high = validAmount(raw['high'], zero: true);
      if (high < low || high > 200) return null;
      return EnergyRate(
        amount: (low + high) / 2,
        low: low,
        high: high,
        source: labelText(raw['source'], 160),
        area: 'Selected charging site',
        day: validDay(raw['reference_date']),
        url: validUrl(raw['source_url']),
        basis: 'station_tariff',
      );
    } catch (_) {
      return null;
    }
  }
}

double validAmount(dynamic v, {bool zero = false}) {
  if (v is! num || !v.isFinite || v < (zero ? 0 : .001) || v > 10000)
    throw const FormatException('Invalid price');
  return v.toDouble();
}

String labelText(dynamic v, int max) {
  if (v is! String || v.isEmpty || v.length > max)
    throw const FormatException('Invalid rate label');
  return v;
}

String validDay(dynamic v) {
  final s = labelText(v, 10), day = DateTime.tryParse(v);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ||
      day == null ||
      day.toIso8601String().substring(0, 10) != s ||
      day.year < 2020 ||
      day.isAfter(DateTime.now().toUtc().add(const Duration(days: 1)))) {
    throw const FormatException('Invalid rate date');
  }
  return s;
}

String validUrl(dynamic v) {
  final s = labelText(v, 500), url = Uri.tryParse(v);
  if (url == null ||
      url.scheme != 'https' ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty)
    throw const FormatException('Invalid rate source');
  return s;
}

class ReferenceEnergyRate {
  ReferenceEnergyRate.fromJson(Map j)
    : energy = labelText(j['energy'], 10),
      point = LatLng(
        validCoordinate(j['latitude'], 15.6, 22.1),
        validCoordinate(j['longitude'], 72.6, 80.95),
      ),
      value = EnergyRate(
        amount: validAmount(j['amount']),
        low: validAmount(j['low']),
        high: validAmount(j['high']),
        source: labelText(j['source'], 160),
        area: labelText(j['area'], 100),
        day: validDay(j['reference_date']),
        url: validUrl(j['source_url']),
        basis: labelText(j['basis'], 30),
      ) {
    if (!['PETROL', 'DIESEL', 'CNG', 'LPG', 'ELECTRIC'].contains(energy) ||
        !['published_reference', 'assumption'].contains(value.basis) ||
        value.low > value.amount ||
        value.amount > value.high)
      throw const FormatException('Invalid reference rate');
  }
  final String energy;
  final LatLng point;
  final EnergyRate value;
}

double validCoordinate(dynamic v, double low, double high) {
  if (v is! num || !v.isFinite || v < low || v > high)
    throw const FormatException('Invalid reference point');
  return v.toDouble();
}

class EnergyPriceBook {
  EnergyPriceBook(this.rates, [this.status = 'bundled']);
  factory EnergyPriceBook.fromJson(Map data) {
    final rows = data['rates'];
    if (data['version'] != 1 ||
        rows is! List ||
        rows.length < 5 ||
        rows.length > 20)
      throw const FormatException('Invalid price book');
    return EnergyPriceBook(
      rows.map((dynamic r) => ReferenceEnergyRate.fromJson(r as Map)).toList(),
      labelText(data['refresh_status'], 30),
    );
  }
  final List<ReferenceEnergyRate> rates;
  final String status;
  EnergyRate forPoint(String energy, LatLng point, {DateTime? now}) {
    final today = (now ?? DateTime.now()).toUtc();
    final published =
        rates
            .where(
              (r) =>
                  r.energy == energy &&
                  r.value.basis == 'published_reference' &&
                  today.difference(DateTime.parse(r.value.day)).inDays <=
                      (energy == 'CNG' ? 90 : 7),
            )
            .toList()
          ..sort(
            (a, b) => rateDistance(
              a.point,
              point,
            ).compareTo(rateDistance(b.point, point)),
          );
    if (published.isNotEmpty &&
        (energy != 'CNG' || rateDistance(published.first.point, point) <= 75)) {
      final r = published.first,
          distance = rateDistance(published.first.point, point);
      final margin = distance > 40 ? .1 : .05;
      return EnergyRate(
        amount: r.value.amount,
        low: r.value.amount * (1 - margin),
        high: r.value.amount * (1 + margin),
        source: r.value.source,
        area:
            distance > 40
                ? '${r.value.area} · applied outside city'
                : r.value.area,
        day: r.value.day,
        url: r.value.url,
        basis: r.value.basis,
      );
    }
    for (final r in rates) {
      if (r.energy == energy && r.value.basis == 'assumption') return r.value;
    }
    return assumedRate(energy);
  }
}

double rateDistance(LatLng a, LatLng b) {
  final x =
          (a.longitude - b.longitude) *
          math.cos((a.latitude + b.latitude) * math.pi / 360),
      y = a.latitude - b.latitude;
  return 111.2 * math.sqrt(x * x + y * y);
}

EnergyRate assumedRate(String energy) {
  final values = switch (energy) {
    'PETROL' => (110.0, 95.0, 130.0),
    'DIESEL' => (100.0, 85.0, 120.0),
    'CNG' => (100.0, 80.0, 125.0),
    'LPG' => (75.0, 55.0, 100.0),
    _ => (22.0, 12.0, 35.0),
  };
  return EnergyRate(
    amount: values.$1,
    low: values.$2,
    high: values.$3,
    source: 'Octane planning assumption',
    area: 'Maharashtra planning assumption',
    day: '2026-12-23',
    url:
        'https://github.com/VipulChoudhary-cmd/octane/blob/main/docs/AUTOMATIC_TRIP_COSTS.md',
  );
}

final energyPriceBookProvider = StreamProvider.autoDispose<EnergyPriceBook>((
  ref,
) async* {
  try {
    yield EnergyPriceBook.fromJson(
      jsonDecode(
            await rootBundle.loadString('assets/vehicles/energy_prices.json'),
          )
          as Map,
    );
  } catch (_) {
    yield EnergyPriceBook(const []);
  }
  // One shared request; no route, GPS, vehicle or account details are sent.
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  try {
    final response = await ref
        .watch(apiClientProvider)
        .dio
        .get<Map<String, dynamic>>(
          'energy/prices',
          cancelToken: cancel,
          options: Options(receiveTimeout: const Duration(seconds: 25)),
        );
    if (response.data != null) yield EnergyPriceBook.fromJson(response.data!);
  } catch (_) {
    /* The bundled dated rate book remains available. */
  }
});

class StopCost {
  const StopCost(this.units, this.rate);
  final double units;
  final EnergyRate rate;
  double get amount => units * rate.amount;
  double get low => units * rate.low;
  double get high => units * rate.high;
}

class TripCost {
  const TripCost({
    required this.amount,
    required this.low,
    required this.high,
    required this.initialRate,
    required this.units,
    required this.stops,
  });
  final double amount, low, high, units;
  final EnergyRate initialRate;
  final List<StopCost> stops;
  double get purchaseAmount => stops.fold(0, (v, s) => v + s.amount);
  double get purchaseLow => stops.fold(0, (v, s) => v + s.low);
  double get purchaseHigh => stops.fold(0, (v, s) => v + s.high);
}

TripCost estimateTripCost({
  required EnergyPlan plan,
  required SavedVehicle vehicle,
  required VehicleSpec spec,
  required LatLng origin,
  required EnergyPriceBook book,
  double? override,
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  EnergyRate select(LatLng point, [TripStation? station]) {
    if (override != null) {
      validAmount(override);
      return EnergyRate(
        amount: override,
        low: override,
        high: override,
        source: 'Your entered price',
        area: 'All trip energy',
        day: today.toIso8601String().substring(0, 10),
        url: '',
        basis: 'manual',
      );
    }
    final listed = station?.chargingPrice;
    if (spec.electric &&
        listed != null &&
        today.toUtc().difference(DateTime.parse(listed.day)).inDays <= 90)
      return listed;
    return book.forPoint(spec.energy, point, now: today);
  }

  final initial = select(origin), losses = spec.electric ? 1.10 : 1.0;
  double position = 0, amount = 0, low = 0, high = 0;
  var current = initial;
  final stops = <StopCost>[];
  void add(double km) {
    final units = math.max(0.0, km) / vehicle.efficiency * losses;
    amount += units * current.amount;
    low += units * current.low;
    high += units * current.high;
  }

  for (final stop in plan.stops) {
    add(stop.distanceKm - position + stop.accessAllowanceKm / 2);
    current = select(stop.station.point, stop.station);
    stops.add(StopCost(stop.addRangeKm / vehicle.efficiency * losses, current));
    add(stop.accessAllowanceKm / 2);
    position = stop.distanceKm;
  }
  add(plan.routeKm - position);
  return TripCost(
    amount: amount,
    low: low,
    high: high,
    units: plan.consumptionUnits * losses,
    initialRate: initial,
    stops: stops,
  );
}
