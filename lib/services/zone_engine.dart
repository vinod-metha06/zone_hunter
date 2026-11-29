import 'dart:math';
import '../models/pickup.dart';

class LatLngCoord {
  final double lat;
  final double lng;
  const LatLngCoord(this.lat, this.lng);
}

class ZoneEngine {
  static const double earthRadiusMeters = 6371000.0;

  /// Calculates geodesic distance in meters between two GPS coordinates
  static double calculateDistanceMeters(LatLngCoord p1, LatLngCoord p2) {
    final dLat = _degToRad(p2.lat - p1.lat);
    final dLng = _degToRad(p2.lng - p1.lng);

    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_degToRad(p1.lat)) *
            cos(_degToRad(p2.lat)) *
            sin(dLng / 2) *
            sin(dLng / 2);

    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadiusMeters * c;
  }

  static double _degToRad(double deg) => deg * (pi / 180.0);
  static double _radToDeg(double rad) => rad * (180.0 / pi);

  /// Checks if player coordinate is outside the safe zone
  static bool isOutsideSafeZone({
    required LatLngCoord playerLocation,
    required LatLngCoord zoneCenter,
    required double currentRadiusMeters,
  }) {
    final distance = calculateDistanceMeters(playerLocation, zoneCenter);
    return distance > currentRadiusMeters;
  }

  /// Calculates real-time animated radius during active shrink
  static double interpolateRadius({
    required double startRadius,
    required double targetRadius,
    required DateTime shrinkStartTime,
    required Duration shrinkDuration,
  }) {
    final elapsedMs = DateTime.now().difference(shrinkStartTime).inMilliseconds;
    final totalMs = shrinkDuration.inMilliseconds;

    if (elapsedMs >= totalMs) return targetRadius;
    if (elapsedMs <= 0) return startRadius;

    final progress = elapsedMs / totalMs; // 0.0 to 1.0
    return startRadius + (targetRadius - startRadius) * progress;
  }

  /// Calculates real-time animated center point if the circle center moves
  static LatLngCoord interpolateCenter({
    required LatLngCoord startCenter,
    required LatLngCoord targetCenter,
    required DateTime shrinkStartTime,
    required Duration shrinkDuration,
  }) {
    final elapsedMs = DateTime.now().difference(shrinkStartTime).inMilliseconds;
    final totalMs = shrinkDuration.inMilliseconds;

    if (elapsedMs >= totalMs) return targetCenter;
    if (elapsedMs <= 0) return startCenter;

    final progress = elapsedMs / totalMs;
    return LatLngCoord(
      startCenter.lat + (targetCenter.lat - startCenter.lat) * progress,
      startCenter.lng + (targetCenter.lng - startCenter.lng) * progress,
    );
  }

  /// Procedurally spawns random pickups (Energy Drinks, Extra Lives)
  /// uniformly inside the given safe zone circle
  static List<Pickup> generateRandomPickups({
    required LatLngCoord center,
    required double radiusMeters,
    required int count,
  }) {
    final random = Random();
    final List<Pickup> items = [];

    for (int i = 0; i < count; i++) {
      // Uniform distribution in circle: r = R * sqrt(u), theta = 2 * pi * v
      final u = random.nextDouble();
      final v = random.nextDouble();
      final r = (radiusMeters * 0.85) * sqrt(u); // keep within 85% of border
      final theta = 2 * pi * v;

      // Convert offset meters to lat/lng
      final dLat = (r * cos(theta)) / earthRadiusMeters;
      final dLng = (r * sin(theta)) / (earthRadiusMeters * cos(_degToRad(center.lat)));

      final itemLat = center.lat + _radToDeg(dLat);
      final itemLng = center.lng + _radToDeg(dLng);

      // 50% Health, 20% Extra Life, 15% Ghost Cloak, 15% Radar Boost
      final roll = random.nextDouble();
      PickupType type;
      if (roll < 0.50) {
        type = PickupType.healthDrink;
      } else if (roll < 0.70) {
        type = PickupType.extraLife;
      } else if (roll < 0.85) {
        type = PickupType.ghostCloak;
      } else {
        type = PickupType.radarBoost;
      }

      items.add(Pickup(
        id: 'pickup_${DateTime.now().millisecondsSinceEpoch}_$i',
        type: type,
        lat: itemLat,
        lng: itemLng,
      ));
    }

    return items;
  }

  /// Procedurally spawns Hunter Energy Boosters across the safe zone
  static List<Pickup> generateRandomHunterBoosters({
    required LatLngCoord center,
    required double radiusMeters,
    required int count,
  }) {
    final random = Random();
    final List<Pickup> items = [];

    for (int i = 0; i < count; i++) {
      final u = random.nextDouble();
      final v = random.nextDouble();
      final r = (radiusMeters * 0.85) * sqrt(u);
      final theta = 2 * pi * v;

      final dLat = (r * cos(theta)) / earthRadiusMeters;
      final dLng = (r * sin(theta)) / (earthRadiusMeters * cos(_degToRad(center.lat)));

      final itemLat = center.lat + _radToDeg(dLat);
      final itemLng = center.lng + _radToDeg(dLng);

      items.add(Pickup(
        id: 'hunter_booster_${DateTime.now().millisecondsSinceEpoch}_$i',
        type: PickupType.hunterBooster,
        lat: itemLat,
        lng: itemLng,
      ));
    }

    return items;
  }

  /// Procedurally spawns health supplements and items scaled dynamically to player counts:
  /// - Energy Drinks (+50 HP for Shadows): ~1.5 per Shadow (min 2)
  /// - Extra Life Totems for Shadows: ~0.5 per Shadow (min 1)
  /// - Hunter Energy Boosters (+50 HP for Hunters): ~2.0 per Hunter (min 2)
  /// - Ghost Cloaks for Hunters: ~1 per Hunter (min 1)
  /// - Radar Scans: scaled to total active players
  static List<Pickup> generatePickupsScaledToPlayers({
    required LatLngCoord center,
    required double radiusMeters,
    required int shadowCount,
    required int hunterCount,
  }) {
    final random = Random();
    final List<Pickup> items = [];

    final safeShadows = max(1, shadowCount);
    final safeHunters = max(1, hunterCount);

    final healthDrinkCount = max(2, (safeShadows * 1.5).round());
    final extraLifeCount = max(1, (safeShadows * 0.5).round());
    final hunterBoosterCount = max(2, (safeHunters * 2.0).round());
    final ghostCloakCount = max(1, safeHunters);
    final radarCount = max(1, ((safeShadows + safeHunters) * 0.3).round());

    final typesToSpawn = <PickupType>[
      ...List.filled(2, PickupType.flareGun), // Exactly 2 Flare Guns on map!
      ...List.filled(healthDrinkCount, PickupType.healthDrink),
      ...List.filled(extraLifeCount, PickupType.extraLife),
      ...List.filled(hunterBoosterCount, PickupType.hunterBooster),
      ...List.filled(ghostCloakCount, PickupType.ghostCloak),
      ...List.filled(radarCount, PickupType.radarBoost),
    ]..shuffle(random);

    for (int i = 0; i < typesToSpawn.length; i++) {
      final u = random.nextDouble();
      final v = random.nextDouble();
      final r = (radiusMeters * 0.85) * sqrt(u);
      final theta = 2 * pi * v;

      final dLat = (r * cos(theta)) / earthRadiusMeters;
      final dLng = (r * sin(theta)) / (earthRadiusMeters * cos(_degToRad(center.lat)));

      final itemLat = center.lat + _radToDeg(dLat);
      final itemLng = center.lng + _radToDeg(dLng);

      items.add(Pickup(
        id: 'scaled_item_${DateTime.now().millisecondsSinceEpoch}_$i',
        type: typesToSpawn[i],
        lat: itemLat,
        lng: itemLng,
      ));
    }

    return items;
  }

  /// Procedurally spawns exactly 2 Flare Guns in the map (visible to Shadows only)
  static List<Pickup> generateFlareGuns({
    required LatLngCoord center,
    required double radiusMeters,
    int count = 2,
  }) {
    final random = Random();
    final List<Pickup> items = [];

    for (int i = 0; i < count; i++) {
      final u = random.nextDouble();
      final v = random.nextDouble();
      final r = (radiusMeters * 0.80) * sqrt(u);
      final theta = 2 * pi * v;

      final dLat = (r * cos(theta)) / earthRadiusMeters;
      final dLng = (r * sin(theta)) / (earthRadiusMeters * cos(_degToRad(center.lat)));

      final itemLat = center.lat + _radToDeg(dLat);
      final itemLng = center.lng + _radToDeg(dLng);

      items.add(Pickup(
        id: 'flare_gun_${DateTime.now().millisecondsSinceEpoch}_$i',
        type: PickupType.flareGun,
        lat: itemLat,
        lng: itemLng,
      ));
    }

    return items;
  }

  /// Calculates a linear supply plane flight path traveling from one point
  /// of the map to another, passing directly through the drop location
  static List<LatLngCoord> calculatePlaneFlightPath({
    required LatLngCoord dropLocation,
    required double zoneRadiusMeters,
  }) {
    final random = Random();
    final angle = random.nextDouble() * 2 * pi;
    final flightDistance = max(500.0, zoneRadiusMeters * 2.2);

    final startLat = dropLocation.lat - _radToDeg((flightDistance * cos(angle)) / earthRadiusMeters);
    final startLng = dropLocation.lng - _radToDeg((flightDistance * sin(angle)) / (earthRadiusMeters * cos(_degToRad(dropLocation.lat))));

    final endLat = dropLocation.lat + _radToDeg((flightDistance * cos(angle)) / earthRadiusMeters);
    final endLng = dropLocation.lng + _radToDeg((flightDistance * sin(angle)) / (earthRadiusMeters * cos(_degToRad(dropLocation.lat))));

    return [LatLngCoord(startLat, startLng), LatLngCoord(endLat, endLng)];
  }
}
