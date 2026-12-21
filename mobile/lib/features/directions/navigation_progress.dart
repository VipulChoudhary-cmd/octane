import 'dart:math' as math;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/features/directions/directions_controller.dart';

double navigationDistance(LatLng a, LatLng b) {
  const radians = math.pi / 180;
  final lat = (b.latitude - a.latitude) * radians;
  final lon = (b.longitude - a.longitude) * radians;
  final h =
      math.pow(math.sin(lat / 2), 2) +
      math.cos(a.latitude * radians) *
          math.cos(b.latitude * radians) *
          math.pow(math.sin(lon / 2), 2);
  return 6371000 * 2 * math.asin(math.sqrt(h.clamp(0, 1)));
}

class RouteProjection {
  const RouteProjection(this.along, this.distance, this.point);
  final double along, distance;
  final LatLng point;
}

/// Local progress tracking; GPS updates never need a map-matching API call.
class NavigationProgress {
  NavigationProgress(this.route) {
    for (var i = 1; i < route.points.length; i++) {
      cumulative.add(
        cumulative.last +
            navigationDistance(route.points[i - 1], route.points[i]),
      );
    }
  }
  final DrivingRoute route;
  final List<double> cumulative = [0];
  double get length => cumulative.last;

  RouteProjection project(LatLng fix, double progress, double lookAhead) {
    var best = RouteProjection(progress, double.infinity, fix);
    // Limit forward jumps at loops, parallel roads and crossing junctions.
    for (var i = 1; i < route.points.length; i++) {
      if (cumulative[i] < progress - 40) continue;
      if (cumulative[i - 1] > progress + lookAhead) break;
      final a = route.points[i - 1], b = route.points[i];
      final scale = math.cos(fix.latitude * math.pi / 180);
      final ax = (a.longitude - fix.longitude) * scale,
          ay = a.latitude - fix.latitude;
      final dx = (b.longitude - a.longitude) * scale,
          dy = b.latitude - a.latitude;
      final squared = dx * dx + dy * dy;
      final t =
          squared == 0 ? 0.0 : (-(ax * dx + ay * dy) / squared).clamp(0.0, 1.0);
      final point = LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      );
      final along = cumulative[i - 1] + (cumulative[i] - cumulative[i - 1]) * t;
      if (along < progress - 40 || along > progress + lookAhead) continue;
      final distance = navigationDistance(fix, point);
      if (distance < best.distance) {
        best = RouteProjection(along, distance, point);
      }
    }
    return best;
  }

  int nextStep(double along) {
    for (var i = 1; i < route.steps.length; i++) {
      if (cumulative[route.steps[i].pointIndex] > along + 12) return i;
    }
    return route.steps.length - 1;
  }

  double remainingMeters(double along) =>
      length <= 0 ? 0 : route.distanceMeters * (1 - along / length).clamp(0, 1);

  double remainingSeconds(double along) {
    var remaining = 0.0;
    for (var i = 0; i < route.steps.length; i++) {
      final start = cumulative[route.steps[i].pointIndex];
      final end =
          i + 1 < route.steps.length
              ? cumulative[route.steps[i + 1].pointIndex]
              : length;
      if (end <= along) continue;
      final fraction =
          end == start
              ? 0.0
              : ((end - math.max(start, along)) / (end - start)).clamp(0, 1);
      remaining += route.steps[i].durationSeconds * fraction;
    }
    return remaining;
  }
}
