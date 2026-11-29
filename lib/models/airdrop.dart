import 'dart:math';

/// Model representing a supply plane flight and airdrop drop location.
///
/// Rules:
/// - When a Shadow fires a Flare Gun, an AirdropEvent is triggered.
/// - An alert is broadcast to ALL players (Hunters & Shadows).
/// - A supply plane flies across the map from start to end over 15 seconds.
/// - The plane drops a supply crate at the designated drop location.
/// - Visibility of the drop location:
///   * HUNTERS: Can see the drop location for 10 SECONDS ONLY.
///   * SHADOWS: Can see the drop location for UP TO 1 MINUTE (60 SECONDS).
///   * SPECTATORS: Can see the drop location throughout the 60 seconds.
class AirdropEvent {
  final String id;
  final String callerId;
  final String callerName;
  final double dropLat;
  final double dropLng;
  final double planeStartLat;
  final double planeStartLng;
  final double planeEndLat;
  final double planeEndLng;
  final DateTime firedAt;
  bool isLooted;
  String? lootedByName;

  AirdropEvent({
    required this.id,
    required this.callerId,
    required this.callerName,
    required this.dropLat,
    required this.dropLng,
    required this.planeStartLat,
    required this.planeStartLng,
    required this.planeEndLat,
    required this.planeEndLng,
    required this.firedAt,
    this.isLooted = false,
    this.lootedByName,
  });

  /// Seconds elapsed since the flare was fired
  int get elapsedSeconds => DateTime.now().difference(firedAt).inSeconds;

  /// Plane flight animation progress: 0.0 at start, 1.0 at 15 seconds (sub-second smooth)
  double get flightProgress {
    final elapsedMs = DateTime.now().difference(firedAt).inMilliseconds;
    return (elapsedMs / 15000.0).clamp(0.0, 1.0);
  }

  /// Heading angle in radians for rotating the plane icon along its flight vector
  double get planeHeadingRadians {
    final dLat = planeEndLat - planeStartLat;
    final dLng = planeEndLng - planeStartLng;
    return atan2(dLng, dLat);
  }

  /// True while the plane is actively flying across the sky (15 seconds)
  bool get isPlaneFlying => elapsedSeconds < 16;

  /// The crate drops from the plane at halfway (7 seconds)
  bool get hasCrateDropped => elapsedSeconds >= 7;

  /// Interpolated real-time coordinate of the flying plane
  double get currentPlaneLat =>
      planeStartLat + (planeEndLat - planeStartLat) * flightProgress;
  double get currentPlaneLng =>
      planeStartLng + (planeEndLng - planeStartLng) * flightProgress;

  /// Visibility Rule 1: Hunters can see drop location for 10 seconds only!
  bool get isVisibleToHunter => elapsedSeconds <= 10;

  /// Visibility Rule 2: Shadows can see drop location for up to 60 seconds (1 minute)!
  bool get isVisibleToShadow => elapsedSeconds <= 60;

  /// Spectator has full vision throughout the 60 seconds
  bool get isVisibleToSpectator => elapsedSeconds <= 60;

  /// Seconds remaining before drop location expires for Hunters
  int get hunterSecondsRemaining => (10 - elapsedSeconds).clamp(0, 10);

  /// Seconds remaining before drop location expires for Shadows
  int get shadowSecondsRemaining => (60 - elapsedSeconds).clamp(0, 60);

  Map<String, dynamic> toJson() => {
        'id': id,
        'caller_id': callerId,
        'caller_name': callerName,
        'drop_lat': dropLat,
        'drop_lng': dropLng,
        'plane_start_lat': planeStartLat,
        'plane_start_lng': planeStartLng,
        'plane_end_lat': planeEndLat,
        'plane_end_lng': planeEndLng,
        'fired_at': firedAt.toIso8601String(),
        'is_looted': isLooted,
        'looted_by_name': lootedByName,
      };

  factory AirdropEvent.fromJson(Map<String, dynamic> json) => AirdropEvent(
        id: json['id'] as String,
        callerId: json['caller_id'] as String,
        callerName: json['caller_name'] as String,
        dropLat: (json['drop_lat'] as num).toDouble(),
        dropLng: (json['drop_lng'] as num).toDouble(),
        planeStartLat: (json['plane_start_lat'] as num).toDouble(),
        planeStartLng: (json['plane_start_lng'] as num).toDouble(),
        planeEndLat: (json['plane_end_lat'] as num).toDouble(),
        planeEndLng: (json['plane_end_lng'] as num).toDouble(),
        firedAt: DateTime.parse(json['fired_at'] as String),
        isLooted: json['is_looted'] as bool? ?? false,
        lootedByName: json['looted_by_name'] as String?,
      );
}
