import 'dart:math';

enum PlayerRole { hunter, shadow, spectator }

enum PlayerStatus { alive, downed, eliminated }

class Player {
  final String id;
  final String nickname;
  final PlayerRole role;
  final bool isHost;
  PlayerStatus status;
  int hp; // 0 to 100
  int extraLives; // Can't be used in the final circle
  double lat;
  double lng;
  DateTime? ghostUntil; // 3-minute invisibility timer for Hunters
  DateTime? downedAt;   // Timestamp when player got knocked out (80s revive timer)
  DateTime lastUpdate;

  Player({
    required this.id,
    required this.nickname,
    required this.role,
    this.isHost = false,
    this.status = PlayerStatus.alive,
    this.hp = 100,
    this.extraLives = 0,
    this.lat = 0.0,
    this.lng = 0.0,
    this.ghostUntil,
    this.downedAt,
    DateTime? lastUpdate,
  }) : lastUpdate = lastUpdate ?? DateTime.now();

  bool get isHunter => role == PlayerRole.hunter;
  bool get isShadow => role == PlayerRole.shadow;
  bool get isSpectator => role == PlayerRole.spectator;
  bool get isDowned => status == PlayerStatus.downed;
  bool get isAlive => status == PlayerStatus.alive;
  bool get isEliminated => status == PlayerStatus.eliminated;
  bool get isGhosted => ghostUntil != null && DateTime.now().isBefore(ghostUntil!);
  int get ghostSecondsRemaining => isGhosted ? ghostUntil!.difference(DateTime.now()).inSeconds : 0;

  String get roleDisplayName {
    switch (role) {
      case PlayerRole.hunter:
        return 'TAGGER';
      case PlayerRole.shadow:
        return 'RUNNER';
      case PlayerRole.spectator:
        return 'OBSERVER';
    }
  }

  String get statusDisplayName {
    switch (status) {
      case PlayerStatus.alive:
        return 'ACTIVE';
      case PlayerStatus.downed:
        return 'FROZEN';
      case PlayerStatus.eliminated:
        return 'TAGGED OUT';
    }
  }

  /// Remaining seconds before tag out (80 seconds thaw window)
  int get thawSecondsRemaining => bleedOutSecondsRemaining;

  /// Remaining seconds before tag out (80 seconds window)
  int get bleedOutSecondsRemaining {
    if (!isDowned || downedAt == null) return 0;
    final elapsed = DateTime.now().difference(downedAt!).inSeconds;
    return max(0, 80 - elapsed);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'nickname': nickname,
    'role': role.name,
    'is_host': isHost,
    'status': status.name,
    'hp': hp,
    'extra_lives': extraLives,
    'lat': lat,
    'lng': lng,
    'ghost_until': ghostUntil?.toIso8601String(),
    'downed_at': downedAt?.toIso8601String(),
  };

  factory Player.fromJson(Map<String, dynamic> json) => Player(
    id: json['id'] as String,
    nickname: json['nickname'] as String? ?? 'Agent',
    role: PlayerRole.values.byName(json['role'] as String),
    isHost: json['is_host'] as bool? ?? false,
    status: PlayerStatus.values.byName(json['status'] as String? ?? 'alive'),
    hp: (json['hp'] as num?)?.toInt() ?? 100,
    extraLives: (json['extra_lives'] as num?)?.toInt() ?? 0,
    lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
    lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
    ghostUntil: json['ghost_until'] != null ? DateTime.parse(json['ghost_until'] as String) : null,
    downedAt: json['downed_at'] != null ? DateTime.parse(json['downed_at'] as String) : null,
  );
}
