import 'zone_config.dart';

enum GameStatus { lobby, active, finished }

class GameRoom {
  final String id;
  String hostId;
  GameStatus status;
  ZoneConfig zoneConfig;
  int currentPhase;
  bool isShrinking;
  double centerLat;
  double centerLng;
  double currentRadius;
  double targetRadius;
  DateTime? phaseStartTime;
  String? winningTeam; // 'HUNTER' or 'SHADOWS'

  GameRoom({
    required this.id,
    required this.hostId,
    this.status = GameStatus.lobby,
    ZoneConfig? zoneConfig,
    this.currentPhase = 1,
    this.isShrinking = false,
    this.centerLat = 0.0,
    this.centerLng = 0.0,
    double? currentRadius,
    double? targetRadius,
    this.phaseStartTime,
    this.winningTeam,
  })  : zoneConfig = zoneConfig ?? const ZoneConfig(),
        currentRadius = currentRadius ?? (zoneConfig ?? const ZoneConfig()).initialRadiusMeters,
        targetRadius = targetRadius ?? (zoneConfig ?? const ZoneConfig()).initialRadiusMeters;

  bool get isFinalZone => currentPhase >= zoneConfig.totalZones;

  /// Remaining seconds in the current zone phase (waiting or shrinking)
  int get zoneSecondsRemaining {
    if (phaseStartTime == null || status != GameStatus.active) return 0;
    final elapsed = DateTime.now().difference(phaseStartTime!).inSeconds;
    if (isShrinking) {
      return (zoneConfig.shrinkDuration.inSeconds - elapsed)
          .clamp(0, zoneConfig.shrinkDuration.inSeconds);
    } else if (!isFinalZone) {
      return (zoneConfig.waitDuration.inSeconds - elapsed)
          .clamp(0, zoneConfig.waitDuration.inSeconds);
    }
    return 0;
  }

  /// Formatted MM:SS string for remaining safe zone time
  String get zoneTimeRemainingFormatted {
    final secs = zoneSecondsRemaining;
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'host_id': hostId,
    'status': status.name,
    'zone_config': zoneConfig.toJson(),
    'current_phase': currentPhase,
    'is_shrinking': isShrinking,
    'center_lat': centerLat,
    'center_lng': centerLng,
    'current_radius': currentRadius,
    'target_radius': targetRadius,
    'phase_start_time': phaseStartTime?.toIso8601String(),
    'winning_team': winningTeam,
  };

  factory GameRoom.fromJson(Map<String, dynamic> json) => GameRoom(
    id: json['id'] as String,
    hostId: json['host_id'] as String,
    status: GameStatus.values.byName(json['status'] as String? ?? 'lobby'),
    zoneConfig: json['zone_config'] != null
        ? ZoneConfig.fromJson(json['zone_config'] as Map<String, dynamic>)
        : const ZoneConfig(),
    currentPhase: (json['current_phase'] as num?)?.toInt() ?? 1,
    isShrinking: json['is_shrinking'] as bool? ?? false,
    centerLat: (json['center_lat'] as num?)?.toDouble() ?? 0.0,
    centerLng: (json['center_lng'] as num?)?.toDouble() ?? 0.0,
    currentRadius: (json['current_radius'] as num?)?.toDouble() ?? 500.0,
    targetRadius: (json['target_radius'] as num?)?.toDouble() ?? 500.0,
    phaseStartTime: json['phase_start_time'] != null
        ? DateTime.parse(json['phase_start_time'] as String)
        : null,
    winningTeam: json['winning_team'] as String?,
  );
}
