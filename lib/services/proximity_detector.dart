import 'dart:async';
import 'zone_engine.dart';
import '../models/player.dart';

enum ProximityTier {
  far,       // > 25m (GPS only)
  nearby,    // 5m - 25m (Radar active, alert sounds)
  tagRange,  // <= 5.0m (Accounts for GPS accuracy at 1-2m physical range!)
}

class ProximityDetector {
  // Consumer GPS has ~3-5m error radius outdoors; 5.0m ensures 1m physical proximity reliably triggers.
  static const double tagThresholdMeters = 5.0;
  static const double nearbyThresholdMeters = 25.0;

  /// Evaluates distance tier between two players
  static ProximityTier evaluateProximity(Player p1, Player p2) {
    final dist = ZoneEngine.calculateDistanceMeters(
      LatLngCoord(p1.lat, p1.lng),
      LatLngCoord(p2.lat, p2.lng),
    );

    if (dist <= tagThresholdMeters) {
      return ProximityTier.tagRange;
    } else if (dist <= nearbyThresholdMeters) {
      return ProximityTier.nearby;
    } else {
      return ProximityTier.far;
    }
  }

  /// Calculates exact distance to target in meters
  static double getDistance(Player p1, Player p2) {
    return ZoneEngine.calculateDistanceMeters(
      LatLngCoord(p1.lat, p1.lng),
      LatLngCoord(p2.lat, p2.lng),
    );
  }

  /// Helper to manage a 5-second revive channel timer
  static Timer startReviveChannel({
    required Function(double progress) onProgress, // 0.0 to 1.0
    required Function() onCompleted,
    required bool Function() isStillInRange,
  }) {
    const totalDuration = Duration(seconds: 5);
    const interval = Duration(milliseconds: 100);
    int elapsedMs = 0;

    return Timer.periodic(interval, (timer) {
      if (!isStillInRange()) {
        timer.cancel();
        onProgress(0.0);
        return;
      }

      elapsedMs += 100;
      final progress = (elapsedMs / totalDuration.inMilliseconds).clamp(0.0, 1.0);
      onProgress(progress);

      if (elapsedMs >= totalDuration.inMilliseconds) {
        timer.cancel();
        onCompleted();
      }
    });
  }
}
