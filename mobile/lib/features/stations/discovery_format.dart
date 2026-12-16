import 'package:octane/features/stations/station.dart';

String formatDistance(double meters) =>
    meters >= 1000
        ? '${(meters / 1000).toStringAsFixed(1)} km'
        : '${meters.round()} m';

String availabilityLabel(FuelAvailability availability) =>
    switch (availability) {
      FuelAvailability.available => 'Available',
      FuelAvailability.unavailable => 'Unavailable',
      FuelAvailability.limited => 'Limited',
      FuelAvailability.unknown => 'Unknown',
    };

String formatFreshness(
  StationFuel fuel, {
  DateTime? now,
  NearbyStations? policy,
}) {
  final reported = fuel.reportedAt;
  if (reported == null) return 'No availability reports';
  final age = (now ?? DateTime.now().toUtc()).difference(reported.toUtc());
  if (age.isNegative) return 'Report time is in the future; freshness unknown';
  final String elapsed;
  if (age.inMinutes == 0) {
    elapsed = 'just now';
  } else if (age.inMinutes == 1) {
    elapsed = '1 minute ago';
  } else if (age.inHours == 0) {
    elapsed = '${age.inMinutes} minutes ago';
  } else if (age.inHours == 1) {
    elapsed = '1 hour ago';
  } else if (age.inDays == 0) {
    elapsed = '${age.inHours} hours ago';
  } else if (age.inDays == 1) {
    elapsed = 'yesterday';
  } else {
    elapsed = '${age.inDays} days ago';
  }
  final staleHours = policy?.staleHours ?? 6;
  final recentHours = policy?.recentHours ?? 2;
  final freshMinutes = policy?.freshMinutes ?? 30;
  final label =
      age > Duration(hours: staleHours)
          ? ' · Stale'
          : age > Duration(hours: recentHours)
          ? ' · Aging'
          : age > Duration(minutes: freshMinutes)
          ? ' · Recent'
          : '';
  return 'Updated $elapsed$label';
}
