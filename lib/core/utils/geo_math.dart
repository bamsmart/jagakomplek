import 'dart:math' as math;

/// Pure geospatial utilities for patrol checkpoint verification.
final class GeoMath {
  const GeoMath._();

  static const double _earthRadiusMeters = 6371000.0;

  /// Great-circle Haversine distance in meters between two WGS84 coordinates.
  static double distanceMeters({
    required double lat1,
    required double lon1,
    required double lat2,
    required double lon2,
  }) {
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final rLat1 = _toRadians(lat1);
    final rLat2 = _toRadians(lat2);

    final a =
        (math.sin(dLat / 2) * math.sin(dLat / 2) +
                math.cos(rLat1) *
                    math.cos(rLat2) *
                    math.sin(dLon / 2) *
                    math.sin(dLon / 2))
            .clamp(0.0, 1.0);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  static double _toRadians(double degrees) => degrees * (math.pi / 180.0);
}
