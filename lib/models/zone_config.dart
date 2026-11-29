enum HunterVisibilityMode {
  visibleUntilZone, // Visible in early game, hidden in late zones (e.g. 2nd last zone)
  alwaysVisible,    // Always shown on Shadows' GPS map
  alwaysInvisible,  // Never shown on GPS (Shadows rely purely on proximity radar)
}

class ZoneConfig {
  final double initialRadiusMeters;
  final double finalRadiusMeters;
  final int totalZones;
  final Duration waitDuration;
  final Duration shrinkDuration;
  final int baseDamagePerSecond;

  // Storm Survival & Damage Rules
  static const double fixedFinalZoneRadius = 20.0; // Final zone is strictly 20 meters radius
  static const int hunterSurvivalSecondsOutside = 100; // 1s = -1 HP (100 HP total)
  static const int shadowSurvivalSecondsOutside = 200; // 2s = -1 HP (100 HP total)

  // Hunter Options
  final int hunterCount;
  final bool randomizeHunters;
  final HunterVisibilityMode hunterVisibility;
  final int? customCutoffZone; // If null, defaults to 2nd to last zone (totalZones - 1)
  final bool isVirtualMode; // True = Virtual 3D Battle Royale (joystick, no GPS/BLE required)

  const ZoneConfig({
    this.initialRadiusMeters = 500.0,
    this.finalRadiusMeters = 20.0,
    this.totalZones = 4,
    this.waitDuration = const Duration(minutes: 2),
    this.shrinkDuration = const Duration(seconds: 45),
    this.baseDamagePerSecond = 5,
    this.hunterCount = 1,
    this.randomizeHunters = false,
    this.hunterVisibility = HunterVisibilityMode.visibleUntilZone,
    this.customCutoffZone,
    this.isVirtualMode = false,
  });

  /// The phase at which the Hunter goes stealth/invisible
  int get cutoffZone => customCutoffZone ?? (totalZones > 1 ? totalZones - 1 : 1);

  /// Evaluates whether Shadows can see the Hunter on the GPS map
  bool isHunterVisible(int currentPhase) {
    switch (hunterVisibility) {
      case HunterVisibilityMode.alwaysVisible:
        return true;
      case HunterVisibilityMode.alwaysInvisible:
        return false;
      case HunterVisibilityMode.visibleUntilZone:
        // Visible up until cutoff zone; hidden in cutoffZone and final zones
        return currentPhase < cutoffZone;
    }
  }

  /// Calculates target radius for any phase index (1 to totalZones)
  double getTargetRadiusForPhase(int phase) {
    if (phase <= 1) return initialRadiusMeters;
    if (phase >= totalZones) return finalRadiusMeters;

    final step = (initialRadiusMeters - finalRadiusMeters) / (totalZones - 1);
    return initialRadiusMeters - ((phase - 1) * step);
  }

  /// Damage increases as circles get smaller
  int getDamageForPhase(int phase) {
    return baseDamagePerSecond * phase;
  }

  Map<String, dynamic> toJson() => {
    'initial_radius': initialRadiusMeters,
    'final_radius': finalRadiusMeters,
    'total_zones': totalZones,
    'wait_sec': waitDuration.inSeconds,
    'shrink_sec': shrinkDuration.inSeconds,
    'base_dps': baseDamagePerSecond,
    'hunter_count': hunterCount,
    'randomize_hunters': randomizeHunters,
    'hunter_visibility': hunterVisibility.name,
    'cutoff_zone': customCutoffZone,
    'is_virtual_mode': isVirtualMode,
  };

  factory ZoneConfig.fromJson(Map<String, dynamic> json) => ZoneConfig(
    initialRadiusMeters: (json['initial_radius'] as num).toDouble(),
    finalRadiusMeters: (json['final_radius'] as num).toDouble(),
    totalZones: (json['total_zones'] as num).toInt(),
    waitDuration: Duration(seconds: (json['wait_sec'] as num).toInt()),
    shrinkDuration: Duration(seconds: (json['shrink_sec'] as num).toInt()),
    baseDamagePerSecond: (json['base_dps'] as num).toInt(),
    hunterCount: (json['hunter_count'] as num?)?.toInt() ?? 1,
    randomizeHunters: json['randomize_hunters'] as bool? ?? false,
    hunterVisibility: json['hunter_visibility'] != null
        ? HunterVisibilityMode.values.byName(json['hunter_visibility'] as String)
        : HunterVisibilityMode.visibleUntilZone,
    customCutoffZone: (json['cutoff_zone'] as num?)?.toInt(),
    isVirtualMode: json['is_virtual_mode'] as bool? ?? false,
  );
}
