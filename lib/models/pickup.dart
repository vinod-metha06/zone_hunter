enum PickupType { healthDrink, extraLife, radarBoost, ghostCloak, hunterBooster, flareGun }

class Pickup {
  final String id;
  final PickupType type;
  final double lat;
  final double lng;
  bool isCollected;

  Pickup({
    required this.id,
    required this.type,
    required this.lat,
    required this.lng,
    this.isCollected = false,
  });

  bool get isHunterOnly => type == PickupType.ghostCloak || type == PickupType.hunterBooster;
  bool get isShadowOnly => type == PickupType.extraLife || type == PickupType.healthDrink || type == PickupType.flareGun;
  bool get isVisibleToShadowsOnly => type == PickupType.flareGun; // Visible strictly to Shadows only!

  String get displayName {
    switch (type) {
      case PickupType.healthDrink:
        return 'Neon Energy Drink (+50 Energy)';
      case PickupType.extraLife:
        return 'Freeze Shield Badge (Blocks 1 Tag)';
      case PickupType.radarBoost:
        return 'Radar Pulse Boost';
      case PickupType.ghostCloak:
        return 'Stealth Cloak (Ghost Mode)';
      case PickupType.hunterBooster:
        return 'Tagger Turbo Sprint (+50 Energy)';
      case PickupType.flareGun:
        return 'Signal Beacon (Calls Supply Drone)';
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'lat': lat,
    'lng': lng,
    'is_collected': isCollected,
  };

  factory Pickup.fromJson(Map<String, dynamic> json) => Pickup(
    id: json['id'] as String,
    type: PickupType.values.byName(json['type'] as String),
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
    isCollected: json['is_collected'] as bool? ?? false,
  );
}
