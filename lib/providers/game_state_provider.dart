import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../models/player.dart';
import '../models/game_room.dart';
import '../models/zone_config.dart';
import '../models/pickup.dart';
import '../models/chat_message.dart';
import '../models/airdrop.dart';
import '../services/zone_engine.dart';
import '../services/game_realtime_service.dart';
import '../services/proximity_detector.dart';
import '../services/bluetooth_guardian.dart';
import '../services/ble_proximity_service.dart';
import '../services/sound_effects_service.dart';
import '../services/device_id_service.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class GameFeedEvent {
  final String id;
  final String message;
  final IconData icon;
  final Color color;
  final DateTime timestamp;

  GameFeedEvent({
    required this.id,
    required this.message,
    required this.icon,
    required this.color,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class KnockoutPing {
  final String shadowName;
  final double lat;
  final double lng;
  final DateTime timestamp;

  KnockoutPing({
    required this.shadowName,
    required this.lat,
    required this.lng,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class GameStateProvider extends ChangeNotifier {
  final GameRealtimeService _realtime = GameRealtimeService();
  final BleProximityService _bleProximity = BleProximityService();

  Player? me;
  GameRoom? room;
  final Map<String, Player> otherPlayers = {};
  List<Pickup> pickups = [];
  List<Player> lobbyRoster = [];
  bool hasMatchStarted = false;

  StreamSubscription<Position>? _gpsSub;
  StreamSubscription? _bluetoothSub;
  Timer? _gameLoopTimer;
  Timer? _reviveTimer;

  bool isOutsideZone = false;
  bool _wasOutsideZone = false;
  int _shadowStormTicksOutside = 0; // Tracks 2-second interval for Shadows (200s total survival)
  int _gameLoopTickCount = 0;
  double? _lastBroadcastLat;
  double? _lastBroadcastLng;
  DateTime? _lastBroadcastAt;
  PlayerStatus? _lastBroadcastStatus;
  PlayerRole? _lastBroadcastRole;
  double reviveProgress = 0.0;
  String? targetedPlayerForAction; // Player within tag/revive range
  double? nearestTargetDistance; // Distance in meters to nearest target (for radar HUD)
  String? nearestTargetName;
  bool isBleTagDetected = false; // True when target is locked via BLE RSSI 1-2m beacon
  bool isShadowInDangerTagRange = false; // True when Shadow is inside a Hunter's tag radius
  double? nearestHunterDistance;
  String? myEliminationReason; // e.g. 'BLUETOOTH_DISABLED', 'BLEED_OUT', 'HUNTER_TAGGED', 'ZONE_STORM'

  // Ghost Alert State
  String? ghostAlertHunterName;
  bool showGhostSplash = false;
  Timer? _ghostSplashDismissTimer;

  // Flare Gun & Backup Inventory State (Visible to Shadows only until fired)
  int myFlareGunCount = 0;
  int myHealthSupplementsCount = 0;
  int myHunterGunCount = 0;
  DateTime? hunterGunExpiresAt;
  bool showHunterGunAlert = false;
  String? hunterGunAlertShadowName;
  Timer? _hunterGunAlertTimer;

  bool get hasFlareGun => myFlareGunCount > 0;
  int get hunterGunSecondsRemaining {
    if (hunterGunExpiresAt == null || myHunterGunCount <= 0) return 0;
    return hunterGunExpiresAt!.difference(DateTime.now()).inSeconds.clamp(0, 120);
  }
  String get hunterGunTimeFormatted {
    final secs = hunterGunSecondsRemaining;
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
  bool get hasHunterGun => myHunterGunCount > 0 && hunterGunSecondsRemaining > 0;
  int get totalBackupItemsCount =>
      myHealthSupplementsCount + myFlareGunCount + (hasHunterGun ? myHunterGunCount : 0);

  // Match Summary Stats
  DateTime? matchStartTime;
  int tagsLanded = 0;
  int supplementsUsed = 0;

  String get matchDurationFormatted {
    if (matchStartTime == null) return '00:00';
    final secs = DateTime.now().difference(matchStartTime!).inSeconds.clamp(0, 86400);
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
  AirdropEvent? activeAirdrop;
  bool showFlareAlertSplash = false;
  String? flareAlertCallerName;
  Timer? _flareAlertDismissTimer;
  bool canLootAirdrop = false;

  // Kill Feed & Knockout Alert State
  final List<GameFeedEvent> feedEvents = [];
  int _feedCounter = 0;
  bool _isDisposed = false;
  KnockoutPing? activeKnockoutPing;
  Timer? _knockoutPingTimer;

  // Team-Isolated Chat State
  final List<ChatMessage> teamMessages = [];
  int unreadChatCount = 0;
  bool isChatSheetOpen = false;

  void addFeedEvent(String message, IconData icon, Color color) {
    final eventId = 'feed_${DateTime.now().millisecondsSinceEpoch}_${_feedCounter++}';
    feedEvents.insert(0, GameFeedEvent(
      id: eventId,
      message: message,
      icon: icon,
      color: color,
    ));
    if (feedEvents.length > 5) feedEvents.removeLast();
    notifyListeners();

    Timer(const Duration(seconds: 2), () {
      if (_isDisposed) return;
      final beforeCount = feedEvents.length;
      feedEvents.removeWhere((e) => e.id == eventId);
      if (feedEvents.length != beforeCount) {
        notifyListeners();
      }
    });
  }

  // Capacity & Game Start Limits
  static const int maxLobbyCapacity = 40;
  static const int minPlayersToStart = 2;
  static const double virtualOriginLat = 12.9716;
  static const double virtualOriginLng = 77.5946;

  // Getters
  bool get isVirtualMode => room?.zoneConfig.isVirtualMode ?? false;
  bool get isRealtimeConnected => _realtime.isConnected;
  bool get isInGame => room != null && room!.status == GameStatus.active;
  bool get isHost => me != null && room != null && (me!.isHost || me!.id == room!.hostId);
  bool get isLobbyFull => lobbyRoster.length >= maxLobbyCapacity;
  int get hunterCount => lobbyRoster.where((p) => p.isHunter).length;
  int get shadowCount => lobbyRoster.where((p) => p.isShadow).length;
  int get spectatorCount => lobbyRoster.where((p) => p.isSpectator).length;
  int get aliveShadowsCount => otherPlayers.values
      .where((p) => p.isShadow && p.isAlive)
      .length + ((me?.isShadow == true && me?.isAlive == true) ? 1 : 0);
  int get aliveHuntersCount => otherPlayers.values
      .where((p) => p.isHunter && p.isAlive)
      .length + ((me?.isHunter == true && me?.isAlive == true) ? 1 : 0);

  /// Evaluates whether the game meets minimum player requirements to start:
  /// - Minimum 2 active players (non-spectators)
  /// - Minimum 1 Hunter and 1 Shadow (unless randomizeHunters is enabled)
  bool get canStartMatch {
    if (kDebugMode) return lobbyRoster.isNotEmpty;
    final activePlayers = lobbyRoster.where((p) => !p.isSpectator).toList();
    if (activePlayers.length < minPlayersToStart) return false;
    if (room?.zoneConfig.randomizeHunters == true) return true;

    final hunters = activePlayers.where((p) => p.isHunter).length;
    final shadows = activePlayers.where((p) => p.isShadow).length;
    return hunters >= 1 && shadows >= 1;
  }

  String? get cannotStartReason {
    if (kDebugMode) {
      return lobbyRoster.isEmpty ? "Waiting for at least 1 player" : null;
    }
    final activePlayers = lobbyRoster.where((p) => !p.isSpectator).toList();
    if (activePlayers.length < minPlayersToStart) {
      return "Need minimum 2 players to start (${activePlayers.length}/2)";
    }
    if (room?.zoneConfig.randomizeHunters == true) return null;

    final hunters = activePlayers.where((p) => p.isHunter).length;
    final shadows = activePlayers.where((p) => p.isShadow).length;
    if (hunters < 1 && shadows < 1) {
      return "Need at least 1 Hunter and 1 Shadow";
    }
    if (hunters < 1) {
      return "Need at least 1 Hunter to start";
    }
    if (shadows < 1) {
      return "Need at least 1 Shadow to start";
    }
    return null;
  }

  /// Returns true if Shadows/Spectators can currently see the Hunter on the GPS map
  bool get isHunterVisibleOnMap {
    if (me?.isSpectator == true) return true; // Spectator has God View!
    if (room == null) return true;
    return room!.zoneConfig.isHunterVisible(room!.currentPhase);
  }

  /// Specific Hunter visibility check (invisible if stealth zone OR ghosted)
  bool isHunterPlayerVisible(Player hunter) {
    if (me?.isSpectator == true) return true; // Spectator sees through ghost cloak & stealth!
    if (hunter.isGhosted) return false;
    return isHunterVisibleOnMap;
  }

  /// Visibility rule:
  /// - Observers see all active players.
  /// - Same team (Shadow<->Shadow, Hunter<->Hunter) always see each other.
  /// - Cross-team (Hunter<->Shadow) only see each other within 5 meters (GPS or BLE).
  bool isPlayerVisibleOnMap(Player player) {
    if (player.isEliminated || player.isSpectator) return false;
    if (me == null) return false;
    if (me!.isSpectator) return true;

    // Same team always visible
    if (me!.isShadow && player.isShadow) return true;
    if (me!.isHunter && player.isHunter) return true;

    // Cross-team: Hunter <-> Shadow
    if (player.isHunter && player.isGhosted) return false;

    final bleDist = _bleProximity.getEstimatedDistanceMeters(player.id);
    final bool bleWithin5m =
        _bleProximity.isWithinTagRange(player.id) || (bleDist != null && bleDist <= 5.0);

    final bool hasValidGps =
        !(me!.lat == 0.0 && me!.lng == 0.0) && !(player.lat == 0.0 && player.lng == 0.0);
    final bool gpsWithin5m =
        hasValidGps && ProximityDetector.getDistance(me!, player) <= 5.0;

    return bleWithin5m || gpsWithin5m;
  }

  String get hunterVisibilityStatusText {
    if (room == null) return "";
    if (isHunterVisibleOnMap) {
      return "HUNTER RADAR: VISIBLE ON MAP";
    } else {
      return "HUNTER RADAR: INVISIBLE (STEALTH ZONE!)";
    }
  }

  /// Join or Create a Game Room
  Future<void> initRoom({
    required String roomId,
    required String nickname,
    required PlayerRole role,
    required bool isHost,
    ZoneConfig? customZoneConfig,
  }) async {
    final config = customZoneConfig ?? const ZoneConfig();

    double initialLat = 0.0;
    double initialLng = 0.0;

    if (config.isVirtualMode) {
      // Spawn player at a random position inside the virtual arena
      final rng = Random();
      final angle = rng.nextDouble() * 2 * pi;
      final dist = rng.nextDouble() * (config.initialRadiusMeters * 0.45);
      final dLat = (dist * cos(angle)) / 111320.0;
      final dLng = (dist * sin(angle)) / (111320.0 * cos(virtualOriginLat * pi / 180.0));
      initialLat = virtualOriginLat + dLat;
      initialLng = virtualOriginLng + dLng;
    } else {
      // 0. Ensure location permission and fetch immediate current position
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      try {
        final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 4),
        );
        initialLat = pos.latitude;
        initialLng = pos.longitude;
      } catch (_) {
        try {
          final lastPos = await Geolocator.getLastKnownPosition();
          if (lastPos != null) {
            initialLat = lastPos.latitude;
            initialLng = lastPos.longitude;
          }
        } catch (_) {}
      }
    }

    // Clear any stale state before joining
    otherPlayers.clear();
    lobbyRoster.clear();
    pickups.clear();
    feedEvents.clear();

    final deviceId = await DeviceIdService.getDeviceId();
    final myPlayer = Player(
      id: deviceId,
      nickname: nickname,
      role: role,
      isHost: isHost,
      lat: initialLat,
      lng: initialLng,
    );
    me = myPlayer;
    hasMatchStarted = false;
    lobbyRoster = [myPlayer];

    room = GameRoom(
      id: roomId,
      hostId: isHost ? myPlayer.id : '',
      zoneConfig: config,
      currentRadius: config.initialRadiusMeters,
      targetRadius: config.initialRadiusMeters,
      centerLat: config.isVirtualMode ? virtualOriginLat : (isHost ? initialLat : 0.0),
      centerLng: config.isVirtualMode ? virtualOriginLng : (isHost ? initialLng : 0.0),
    );

    // Setup callbacks
    _realtime.onConnectionChanged = () => notifyListeners();
    _realtime.onRosterUpdated = (rosterData) {
      // Deduplicate Presence roster by device/player ID (keeps latest entry)
      final Map<String, Player> deduped = {};
      for (final d in rosterData) {
        final p = Player.fromJson(d);
        deduped[p.id] = p;
      }
      lobbyRoster = deduped.values.toList();
      final activeIds = deduped.keys.toSet();

      // Never keep self in otherPlayers
      if (me != null) {
        otherPlayers.remove(me!.id);
      }

      for (final p in lobbyRoster) {
        if (p.id == me?.id) continue;
        if (!otherPlayers.containsKey(p.id)) {
          otherPlayers[p.id] = p;
        } else if (p.lat != 0.0 || p.lng != 0.0) {
          // Merge latest coordinates if newer/valid
          final existing = otherPlayers[p.id]!;
          existing.lat = p.lat;
          existing.lng = p.lng;
          existing.lastUpdate = DateTime.now();
        }
      }

      // Remove players who left or dropped from Presence (with 15s reconnect grace for weak internet)
      if (activeIds.isNotEmpty) {
        final now = DateTime.now();
        final droppedIds = otherPlayers.keys.where((id) {
          if (activeIds.contains(id)) return false;
          final existing = otherPlayers[id]!;
          final seenViaBle = _bleProximity.getSmoothedRssi(id) != null;
          final recentlyActive = now.difference(existing.lastUpdate).inSeconds < 15;
          return !seenViaBle && !recentlyActive;
        }).toList();
        for (final id in droppedIds) {
          final dropped = otherPlayers.remove(id);
          if (hasMatchStarted && dropped != null) {
            addFeedEvent(
              "${dropped.nickname} disconnected from match",
              Icons.person_off,
              Colors.grey,
            );
          }
        }
      }

      _checkProximities();
      if (!hasMatchStarted &&
          lobbyRoster.isNotEmpty &&
          me != null &&
          !lobbyRoster.any((p) => p.isHost)) {
        // Host Auto-Migration: promote deterministic first player in roster
        final sorted = List<Player>.from(lobbyRoster)
          ..sort((a, b) => a.id.compareTo(b.id));
        if (sorted.first.id == me!.id) {
          me = Player(
            id: me!.id,
            nickname: me!.nickname,
            role: me!.role,
            isHost: true,
            status: me!.status,
            hp: me!.hp,
            extraLives: me!.extraLives,
            lat: me!.lat,
            lng: me!.lng,
          );
          room?.hostId = me!.id;
          _realtime.updatePresence(me!);
          addFeedEvent("You were promoted to Room Host!", Icons.star, Colors.amberAccent);
        }
      }
      if (hasMatchStarted) {
        _checkWinConditions();
      }
      notifyListeners();
    };

    _realtime.onMatchStarted = (roleAssignments) {
      // If host randomized roles, apply assigned role to self and others (except spectators)
      if (roleAssignments != null && me != null && !me!.isSpectator && roleAssignments.containsKey(me!.id)) {
        final assigned = roleAssignments[me!.id] == 'hunter' ? PlayerRole.hunter : PlayerRole.shadow;
        me = Player(
          id: me!.id,
          nickname: me!.nickname,
          role: assigned,
          isHost: me!.isHost,
          status: me!.status,
          hp: me!.hp,
          extraLives: me!.extraLives,
          lat: me!.lat,
          lng: me!.lng,
        );
      }

      if (roleAssignments != null) {
        for (final entry in roleAssignments.entries) {
          if (otherPlayers.containsKey(entry.key)) {
            final p = otherPlayers[entry.key]!;
            otherPlayers[entry.key] = Player(
              id: p.id,
              nickname: p.nickname,
              role: entry.value == 'hunter' ? PlayerRole.hunter : PlayerRole.shadow,
              isHost: p.isHost,
              status: p.status,
              hp: p.hp,
              extraLives: p.extraLives,
              lat: p.lat,
              lng: p.lng,
            );
          }
        }
      }

      hasMatchStarted = true;
      matchStartTime = DateTime.now();
      tagsLanded = 0;
      supplementsUsed = 0;
      room?.status = GameStatus.active;
      if (!isVirtualMode) {
        _startBluetoothMonitoring();
        if (me != null && !me!.isSpectator) {
          _bleProximity.onProximityUpdated = () {
            _checkProximities();
            notifyListeners();
          };
          _bleProximity.start(me!.id);
        }
      }
      try {
        WakelockPlus.enable();
      } catch (_) {}
      _startGameLoop();
      notifyListeners();
    };

    _realtime.onPlayerLocationReceived = (updated) {
      if (updated.id == me?.id) return;
      final existing = otherPlayers[updated.id];
      if (existing != null && updated.lat == 0.0 && updated.lng == 0.0) {
        updated.lat = existing.lat;
        updated.lng = existing.lng;
      }
      updated.lastUpdate = DateTime.now();
      otherPlayers[updated.id] = updated;
      _checkProximities();
      notifyListeners();
    };

    _realtime.onPlayerTagged = (hunterId, targetId) {
      final hunterName = (hunterId == me?.id) ? me?.nickname : otherPlayers[hunterId]?.nickname ?? 'Tagger';
      final targetName = (targetId == me?.id) ? me?.nickname : otherPlayers[targetId]?.nickname ?? 'Runner';

      if (targetId == me?.id) {
        _handleSelfTagged(hunterName: hunterName);
      } else if (otherPlayers.containsKey(targetId)) {
        final tagged = otherPlayers[targetId]!;
        otherPlayers[targetId] = Player(
          id: tagged.id,
          nickname: tagged.nickname,
          role: PlayerRole.spectator,
          isHost: tagged.isHost,
          status: PlayerStatus.eliminated,
          hp: 0,
          extraLives: 0,
          lat: tagged.lat,
          lng: tagged.lng,
        );
      }

      addFeedEvent("$targetName was tagged by $hunterName & is now Observer!", Icons.remove_red_eye, Colors.cyanAccent);
      _checkProximities();
      _checkWinConditions();
      notifyListeners();
    };

    _realtime.onPlayerRevived = (targetId, reviverId) {
      final targetName = (targetId == me?.id) ? me?.nickname : otherPlayers[targetId]?.nickname ?? 'Runner';
      final reviverName = (reviverId == me?.id) ? me?.nickname : otherPlayers[reviverId]?.nickname ?? 'Ally';

      if (targetId == me?.id) {
        me!.status = PlayerStatus.alive;
        me!.hp = 50;
        me!.downedAt = null;
      } else if (otherPlayers.containsKey(targetId)) {
        otherPlayers[targetId]!.status = PlayerStatus.alive;
        otherPlayers[targetId]!.hp = 50;
        otherPlayers[targetId]!.downedAt = null;
      }

      addFeedEvent("$targetName was unfrozen by $reviverName! ✋", Icons.front_hand, Colors.greenAccent);
      notifyListeners();
    };

    _realtime.onShadowKnockedOut = (shadowId, shadowName, lat, lng, reason, hunterName) {
      if (otherPlayers.containsKey(shadowId)) {
        otherPlayers[shadowId]!.status = PlayerStatus.downed;
        otherPlayers[shadowId]!.downedAt = DateTime.now();
      }

      // Add to Feed
      if (reason == 'ZONE_STORM') {
        addFeedEvent("$shadowName was frozen outside the play arena! ❄️", Icons.warning_amber_rounded, Colors.orangeAccent);
      } else {
        addFeedEvent("$shadowName was frozen by ${hunterName ?? 'a Tagger'}! ❄️", Icons.flash_on, Colors.cyanAccent);
      }

      // TAGGERS get 3-Second Freeze Ping on Map!
      if (me?.isHunter == true) {
        activeKnockoutPing = KnockoutPing(shadowName: shadowName, lat: lat, lng: lng);
        _knockoutPingTimer?.cancel();
        _knockoutPingTimer = Timer(const Duration(seconds: 3), () {
          activeKnockoutPing = null;
          notifyListeners();
        });
      }

      notifyListeners();
    };

    _realtime.onPlayerEliminated = (playerId, playerName, reason) {
      if (reason == 'LEFT_MATCH') {
        otherPlayers.remove(playerId);
        addFeedEvent("$playerName left the match", Icons.person_off, Colors.grey);
        _checkProximities();
        _checkWinConditions();
        notifyListeners();
        return;
      }
      if (reason == 'HUNTER_TAGGED') {
        if (otherPlayers.containsKey(playerId)) {
          final tagged = otherPlayers[playerId]!;
          otherPlayers[playerId] = Player(
            id: tagged.id,
            nickname: tagged.nickname,
            role: PlayerRole.spectator,
            isHost: tagged.isHost,
            status: PlayerStatus.eliminated,
            hp: 0,
            extraLives: 0,
            lat: tagged.lat,
            lng: tagged.lng,
          );
        }
        _checkProximities();
        _checkWinConditions();
        notifyListeners();
        return;
      }
      if (otherPlayers.containsKey(playerId)) {
        otherPlayers[playerId]!.status = PlayerStatus.eliminated;
      }
      if (reason == 'BLUETOOTH_DISABLED') {
        addFeedEvent("$playerName was disqualified (Bluetooth turned off!)", Icons.bluetooth_disabled, Colors.red.shade900);
      } else if (reason == 'ZONE_STORM') {
        addFeedEvent("$playerName was benched outside the arena bounds", Icons.warning_amber_rounded, Colors.orangeAccent);
      } else {
        addFeedEvent("$playerName's thaw timer expired (Tagged Out)", Icons.timer_off, Colors.red.shade800);
      }
      _checkWinConditions();
      notifyListeners();
    };

    _realtime.onPickupCollected = (pickupId, collectorId) {
      final item = pickups.where((p) => p.id == pickupId).firstOrNull;
      if (item != null) item.isCollected = true;
      notifyListeners();
    };

    _realtime.onPickupsSynced = (itemsData) {
      pickups = itemsData
          .map((d) => Pickup.fromJson(Map<String, dynamic>.from(d as Map)))
          .toList();
      notifyListeners();
    };

    _realtime.onZoneSyncReceived = (payload) {
      _applyZoneSync(payload);
    };

    _realtime.onHunterGhosted = (hunterId, hunterName, durationSec) {
      final ghostEnd = DateTime.now().add(Duration(seconds: durationSec));

      if (otherPlayers.containsKey(hunterId)) {
        final p = otherPlayers[hunterId]!;
        otherPlayers[hunterId] = Player(
          id: p.id,
          nickname: p.nickname,
          role: p.role,
          isHost: p.isHost,
          status: p.status,
          hp: p.hp,
          extraLives: p.extraLives,
          lat: p.lat,
          lng: p.lng,
          ghostUntil: ghostEnd,
        );
      }

      // Trigger auto-dismissible red splash alert for Shadows
      if (me?.isShadow == true) {
        ghostAlertHunterName = hunterName;
        showGhostSplash = true;
        _ghostSplashDismissTimer?.cancel();
        _ghostSplashDismissTimer = Timer(const Duration(seconds: 4), () {
          showGhostSplash = false;
          notifyListeners();
        });
      }

      notifyListeners();
    };

    // 11. Team Chat filtering and reception
    _realtime.onTeamMessageReceived = (msg) {
      // Team isolation: only deliver if sender's team matches my team OR I am a spectator
      if (me != null && (msg.team == me!.role || me!.isSpectator)) {
        teamMessages.add(msg);
        if (!isChatSheetOpen && msg.senderId != me!.id) {
          unreadChatCount++;
        }
        notifyListeners();
      }
    };

    // 12. Listen to Flare Gun Fired (Alert to all players: Hunters & Shadows)
    _realtime.onFlareFired = (airdrop) {
      activeAirdrop = airdrop;
      flareAlertCallerName = airdrop.callerName;
      showFlareAlertSplash = true;

      // Broadcast alert in feed to all players
      addFeedEvent(
        "${airdrop.callerName} launched a SIGNAL BEACON! Supply drone incoming! 📡",
        Icons.radar,
        Colors.cyanAccent,
      );

      _flareAlertDismissTimer?.cancel();
      _flareAlertDismissTimer = Timer(const Duration(seconds: 5), () {
        showFlareAlertSplash = false;
        notifyListeners();
      });

      notifyListeners();
    };

    // 13. Listen to Airdrop Crate Looted
    _realtime.onAirdropLooted = (airdropId, looterName) {
      if (activeAirdrop?.id == airdropId) {
        activeAirdrop!.isLooted = true;
        activeAirdrop!.lootedByName = looterName;
        if (me?.isHunter == true) {
          HapticFeedback.heavyImpact();
          HapticFeedback.vibrate();
          SoundEffectsService().playZoneWarning();
          hunterGunAlertShadowName = looterName;
          showHunterGunAlert = true;
          _hunterGunAlertTimer?.cancel();
          _hunterGunAlertTimer = Timer(const Duration(seconds: 5), () {
            showHunterGunAlert = false;
            notifyListeners();
          });
          addFeedEvent(
            "⚠️ ALERT: $looterName has the Hunter Gun! (Active 2m)",
            Icons.gps_fixed,
            Colors.redAccent,
          );
        } else {
          addFeedEvent(
            "$looterName captured the Drone Supply Drop! 📦",
            Icons.inventory_2,
            Colors.amberAccent,
          );
        }
        notifyListeners();
      }
    };

    // 14. Listen to Hunter Killing Gun Shot (reduces Hunter HP by 50)
    _realtime.onHunterShot = (shooterId, targetHunterId, damage) {
      final shooterName = otherPlayers[shooterId]?.nickname ?? 'Runner';
      if (targetHunterId == me?.id && me != null && me!.isAlive) {
        HapticFeedback.heavyImpact();
        HapticFeedback.vibrate();
        SoundEffectsService().playTagHit();
        me!.hp = (me!.hp - damage).clamp(0, 100);
        addFeedEvent(
          "💥 Hit by $shooterName's Hunter Gun! (-$damage HP)",
          Icons.gps_fixed,
          Colors.redAccent,
        );
        if (me!.hp <= 0) {
          me!.status = PlayerStatus.eliminated;
          myEliminationReason = 'HUNTER_GUN';
          _realtime.broadcastPlayerEliminated(
            playerId: me!.id,
            playerName: me!.nickname,
            reason: 'HUNTER_GUN',
          );
        }
        _checkWinConditions();
        notifyListeners();
      } else if (otherPlayers.containsKey(targetHunterId)) {
        final target = otherPlayers[targetHunterId]!;
        target.hp = (target.hp - damage).clamp(0, 100);
        if (target.hp <= 0) {
          target.status = PlayerStatus.eliminated;
        }
        addFeedEvent(
          "🔫 $shooterName hit ${target.nickname} (-$damage HP)!",
          Icons.gps_fixed,
          Colors.orangeAccent,
        );
        _checkWinConditions();
        notifyListeners();
      }
    };

    await _realtime.joinRoom(roomId: roomId, me: me!);
    if (!config.isVirtualMode) {
      await _startGps();
    } else {
      _realtime.broadcastLocation(me!);
    }
    notifyListeners();
  }

  /// Start the GPS stream
  Future<void> _startGps() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    // Immediately fetch location and update player/room center
    try {
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 4),
      );
      if (me != null) {
        me!.lat = pos.latitude;
        me!.lng = pos.longitude;
        if (isHost && (room?.centerLat == 0.0 || room?.centerLat == null)) {
          room?.centerLat = pos.latitude;
          room?.centerLng = pos.longitude;
        }
        _realtime.broadcastLocation(me!);
        _checkProximities();
        notifyListeners();
      }
    } catch (_) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null && me != null) {
          me!.lat = last.latitude;
          me!.lng = last.longitude;
          if (isHost && (room?.centerLat == 0.0 || room?.centerLat == null)) {
            room?.centerLat = last.latitude;
            room?.centerLng = last.longitude;
          }
          _realtime.broadcastLocation(me!);
          _checkProximities();
          notifyListeners();
        }
      } catch (_) {}
    }

    _gpsSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
      ),
    ).listen((pos) {
      if (me == null) return;
      me!.lat = pos.latitude;
      me!.lng = pos.longitude;

      // Host sets initial game center based on host's location
      if (isHost && room!.centerLat == 0.0) {
        room!.centerLat = pos.latitude;
        room!.centerLng = pos.longitude;
      }

      _broadcastLocationIfNeeded();
      _checkPickups();
      _checkProximities();
      notifyListeners();
    });
  }

  /// Sends a compact GPS update only when moved >= 1.5m, state changed, or 5s heartbeat elapsed
  void _broadcastLocationIfNeeded({bool force = false}) {
    if (me == null || (me!.lat == 0.0 && me!.lng == 0.0)) return;
    final now = DateTime.now();

    bool shouldSend = force ||
        _lastBroadcastAt == null ||
        _lastBroadcastLat == null ||
        _lastBroadcastLng == null ||
        _lastBroadcastStatus != me!.status ||
        _lastBroadcastRole != me!.role ||
        now.difference(_lastBroadcastAt!).inSeconds >= 5;

    if (!shouldSend) {
      final movedMeters = ZoneEngine.calculateDistanceMeters(
        LatLngCoord(_lastBroadcastLat!, _lastBroadcastLng!),
        LatLngCoord(me!.lat, me!.lng),
      );
      if (movedMeters >= 1.5) {
        shouldSend = true;
      }
    }

    if (shouldSend) {
      _realtime.broadcastLocation(me!);
      _lastBroadcastLat = me!.lat;
      _lastBroadcastLng = me!.lng;
      _lastBroadcastAt = now;
      _lastBroadcastStatus = me!.status;
      _lastBroadcastRole = me!.role;
    }
  }

  /// Add a pickup manually (Host tap on map)
  void addPickupManual(PickupType type, double lat, double lng) {
    pickups.add(Pickup(
      id: 'pickup_manual_${DateTime.now().millisecondsSinceEpoch}_${pickups.length}',
      type: type,
      lat: lat,
      lng: lng,
    ));
    notifyListeners();
  }

  /// Remove a pickup (Host tap on item to delete)
  void removePickup(String id) {
    pickups.removeWhere((p) => p.id == id);
    notifyListeners();
  }

  /// Clear all placed pickups
  void clearPickups() {
    pickups.clear();
    notifyListeners();
  }

  /// Automatically allocates energy drinks & totems based on number of Shadows
  void autoAllocatePickupsForShadows({int multiplier = 2}) {
    if (room == null || me == null) return;
    final centerLat = room!.centerLat != 0.0 ? room!.centerLat : me!.lat;
    final centerLng = room!.centerLng != 0.0 ? room!.centerLng : me!.lng;
    final radius = room!.currentRadius;

    final shadows = lobbyRoster.where((p) => p.isShadow).length;
    // Scale count: e.g. 1 shadow -> 4 items, 3 shadows -> 6-8 items
    final count = max(4, shadows * multiplier);

    pickups = ZoneEngine.generateRandomPickups(
      center: LatLngCoord(centerLat, centerLng),
      radiusMeters: radius,
      count: count,
    );
    notifyListeners();
  }

  /// Automatically allocates Hunter Energy Boosters across the safe zone
  void autoAllocateHunterBoosters({int? count}) {
    if (room == null || me == null) return;
    final centerLat = room!.centerLat != 0.0 ? room!.centerLat : me!.lat;
    final centerLng = room!.centerLng != 0.0 ? room!.centerLng : me!.lng;
    final radius = room!.currentRadius;

    final hunters = max(1, lobbyRoster.where((p) => p.isHunter).length);
    final boostCount = count ?? max(2, hunters * 2);

    final hunterBoosters = ZoneEngine.generateRandomHunterBoosters(
      center: LatLngCoord(centerLat, centerLng),
      radiusMeters: radius,
      count: boostCount,
    );

    pickups.addAll(hunterBoosters);
    notifyListeners();
  }

  /// Random health supplement allocation dynamically scaled based on the number count of players:
  /// - Energy Drinks (+50 HP) scaled to Shadows (~1.5 per Shadow)
  /// - Hunter Energy Boosters (+50 HP) scaled to Hunters (~2 per Hunter)
  /// - Extra Life Totems & Ghost Cloaks
  void autoAllocateSupplementsBasedOnPlayerCount() {
    if (room == null || me == null) return;
    final centerLat = room!.centerLat != 0.0 ? room!.centerLat : me!.lat;
    final centerLng = room!.centerLng != 0.0 ? room!.centerLng : me!.lng;
    final radius = room!.currentRadius;

    final shadows = max(1, lobbyRoster.where((p) => p.isShadow).length);
    final hunters = max(1, lobbyRoster.where((p) => p.isHunter).length);

    pickups = ZoneEngine.generatePickupsScaledToPlayers(
      center: LatLngCoord(centerLat, centerLng),
      radiusMeters: radius,
      shadowCount: shadows,
      hunterCount: hunters,
    );
    notifyListeners();
  }

  /// Host starts the match (Requires min 2 players: 1 Hunter & 1 Shadow)
  bool startMatch() {
    if (!isHost || room == null || me == null) return false;
    if (!canStartMatch) {
      debugPrint('[GameStateProvider] Cannot start match: $cannotStartReason');
      return false;
    }

    room!.status = GameStatus.active;
    hasMatchStarted = true;
    room!.centerLat = me!.lat;
    room!.centerLng = me!.lng;
    room!.currentPhase = 1;
    room!.currentRadius = room!.zoneConfig.initialRadiusMeters;
    room!.targetRadius = room!.zoneConfig.initialRadiusMeters;
    room!.phaseStartTime = DateTime.now();

    // Handle Random Hunter Allocation if enabled (Spectators are excluded)
    Map<String, String>? roleAssignments;
    final activePlayers = lobbyRoster.where((p) => !p.isSpectator).toList();
    if (room!.zoneConfig.randomizeHunters && activePlayers.isNotEmpty) {
      roleAssignments = {};
      final shuffled = List<Player>.from(activePlayers)..shuffle();
      final numHunters = max(1, min(room!.zoneConfig.hunterCount, shuffled.length - 1));

      for (int i = 0; i < shuffled.length; i++) {
        final assigned = (i < numHunters) ? 'hunter' : 'shadow';
        roleAssignments[shuffled[i].id] = assigned;

        // Apply locally to self if matched and not spectator
        if (shuffled[i].id == me!.id && !me!.isSpectator) {
          me = Player(
            id: me!.id,
            nickname: me!.nickname,
            role: assigned == 'hunter' ? PlayerRole.hunter : PlayerRole.shadow,
            isHost: me!.isHost,
            status: me!.status,
            hp: me!.hp,
            extraLives: me!.extraLives,
            lat: me!.lat,
            lng: me!.lng,
          );
        }
      }
    }

    // If host hasn't placed any pickups, auto-generate supplements scaled to player counts
    if (pickups.isEmpty) {
      autoAllocateSupplementsBasedOnPlayerCount();
    } else if (!pickups.any((p) => p.type == PickupType.hunterBooster)) {
      // Ensure Hunter Energy Boosters exist on map for health recharge
      autoAllocateHunterBoosters();
    }

    _syncZoneToAll();
    _realtime.broadcastPickupsSync(pickups.map((p) => p.toJson()).toList());
    _realtime.broadcastMatchStarted(roleAssignments: roleAssignments);
    if (!isVirtualMode) {
      _startBluetoothMonitoring();
    }
    _startGameLoop();
    notifyListeners();
    return true;
  }

  /// 1-Second Game Loop
  void _startGameLoop() {
    _gameLoopTimer?.cancel();
    _gameLoopTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (room == null || room!.status != GameStatus.active || me == null) return;

      // 1. Calculate Zone Radius during shrink
      if (room!.isShrinking && room!.phaseStartTime != null) {
        room!.currentRadius = ZoneEngine.interpolateRadius(
          startRadius: room!.currentRadius,
          targetRadius: room!.targetRadius,
          shrinkStartTime: room!.phaseStartTime!,
          shrinkDuration: room!.zoneConfig.shrinkDuration,
        );

        if (room!.currentRadius <= room!.targetRadius) {
          room!.isShrinking = false;
          room!.currentRadius = room!.targetRadius;
          room!.phaseStartTime = DateTime.now(); // Start wait timer for this zone
          if (isHost) _syncZoneToAll();
        }
      }

      // 2. Check if Host should trigger next shrink & 20s warning vibration
      if (!room!.isShrinking && !room!.isFinalZone && room!.phaseStartTime != null) {
        final remainingSecs = room!.zoneSecondsRemaining;
        if (remainingSecs == 20) {
          HapticFeedback.heavyImpact();
          HapticFeedback.vibrate();
          SoundEffectsService().playZoneWarning();
          addFeedEvent("⚠️ Safe zone shrinking in 20 seconds!", Icons.warning_amber_rounded, Colors.redAccent);
        } else if (remainingSecs == 10 || (remainingSecs > 0 && remainingSecs <= 5)) {
          HapticFeedback.mediumImpact();
        }
      }

      if (isHost && !room!.isShrinking && room!.phaseStartTime != null) {
        final elapsed = DateTime.now().difference(room!.phaseStartTime!);
        if (elapsed >= room!.zoneConfig.waitDuration && !room!.isFinalZone) {
          _triggerNextZone();
        }
      }

      // 3. Storm Damage Check for Shadows and Hunters (Spectators immune)
      if (me != null && me!.isAlive && !me!.isSpectator) {
        final outside = ZoneEngine.isOutsideSafeZone(
          playerLocation: LatLngCoord(me!.lat, me!.lng),
          zoneCenter: LatLngCoord(room!.centerLat, room!.centerLng),
          currentRadiusMeters: room!.currentRadius,
        );
        isOutsideZone = outside;

        if (outside) {
          if (!_wasOutsideZone) {
            HapticFeedback.heavyImpact();
            HapticFeedback.vibrate();
            SoundEffectsService().playZoneWarning();
            addFeedEvent("⚠️ OUTSIDE SAFE ZONE! Get back inside!", Icons.warning_amber_rounded, Colors.redAccent);
          } else if (_gameLoopTickCount % 2 == 0) {
            HapticFeedback.mediumImpact();
          }
        }
        _wasOutsideZone = outside;

        if (outside) {
          if (me!.isHunter) {
            // Hunter: 100 seconds max outside safe zone. 1 second outside = -1 HP
            me!.hp = (me!.hp - 1).clamp(0, 100);
            if (me!.hp == 0) {
              me!.status = PlayerStatus.eliminated;
              myEliminationReason = 'ZONE_STORM';
              _realtime.broadcastPlayerEliminated(
                playerId: me!.id,
                playerName: me!.nickname,
                reason: 'ZONE_STORM',
              );
              addFeedEvent("${me!.nickname} (Hunter) succumbed to storm (100s timeout)", Icons.warning_amber_rounded, Colors.orangeAccent);
              _checkWinConditions();
            }
          } else if (me!.isShadow) {
            // Shadow: 200 seconds max outside safe zone. 2 seconds outside = -1 HP
            _shadowStormTicksOutside++;
            if (_shadowStormTicksOutside % 2 == 0) {
              me!.hp = (me!.hp - 1).clamp(0, 100);
              if (me!.hp == 0) {
                _handleSelfDowned();
              }
            }
          }
        }
      }

      // 4. 80-Second Bleed-out Check
      if (me!.isDowned && me!.bleedOutSecondsRemaining <= 0) {
        me!.status = PlayerStatus.eliminated;
        _realtime.broadcastPlayerEliminated(
          playerId: me!.id,
          playerName: me!.nickname,
          reason: 'BLEED_OUT',
        );
        addFeedEvent("${me!.nickname} bled out and was eliminated", Icons.heart_broken, Colors.red.shade800);
      }

      for (final other in otherPlayers.values) {
        if (other.isDowned && other.bleedOutSecondsRemaining <= 0) {
          other.status = PlayerStatus.eliminated;
        }
      }

      // 5. Check Proximity to Airdrop Crate (within 5 meters)
      if (activeAirdrop != null && !activeAirdrop!.isLooted && activeAirdrop!.hasCrateDropped && me != null && me!.isAlive) {
        final dist = ZoneEngine.calculateDistanceMeters(
          LatLngCoord(me!.lat, me!.lng),
          LatLngCoord(activeAirdrop!.dropLat, activeAirdrop!.dropLng),
        );
        canLootAirdrop = dist <= 5.0;
      } else {
        canLootAirdrop = false;
      }

      // 6. Clean up fully expired airdrop (after 70s)
      if (activeAirdrop != null && activeAirdrop!.elapsedSeconds > 70) {
        activeAirdrop = null;
        canLootAirdrop = false;
      }

      // 6.5 Expire Shadow's Airdrop Hunter Gun after 2 minutes
      if (myHunterGunCount > 0 &&
          hunterGunExpiresAt != null &&
          DateTime.now().isAfter(hunterGunExpiresAt!)) {
        myHunterGunCount = 0;
        hunterGunExpiresAt = null;
        addFeedEvent(
          "⌛ Hunter Gun expired (2-minute limit reached).",
          Icons.timer_off,
          Colors.orangeAccent,
        );
      }

      // 7. Adaptive GPS broadcast (every 1.5m moved or 5s heartbeat) + local proximity check
      _gameLoopTickCount++;
      if (_gameLoopTickCount % 2 == 0) {
        _broadcastLocationIfNeeded();
      }
      _checkProximities();

      _checkWinConditions();
      notifyListeners();
    });
  }

  void _triggerNextZone() {
    if (room == null) return;
    room!.currentPhase += 1;
    room!.isShrinking = true;
    room!.phaseStartTime = DateTime.now();
    room!.targetRadius = room!.zoneConfig.getTargetRadiusForPhase(room!.currentPhase);
    _syncZoneToAll();
  }

  void _syncZoneToAll() {
    if (room == null) return;
    _realtime.broadcastZoneState({
      'status': room!.status.name,
      'phase': room!.currentPhase,
      'is_shrinking': room!.isShrinking,
      'center_lat': room!.centerLat,
      'center_lng': room!.centerLng,
      'current_radius': room!.currentRadius,
      'target_radius': room!.targetRadius,
      'is_virtual_mode': room!.zoneConfig.isVirtualMode,
      'phase_start_time': room!.phaseStartTime?.toIso8601String(),
    });
  }

  void _applyZoneSync(Map<String, dynamic> data) {
    if (room == null) return;
    room!.status = GameStatus.values.byName(data['status']);
    room!.currentPhase = data['phase'];
    room!.isShrinking = data['is_shrinking'];
    room!.centerLat = data['center_lat'];
    room!.centerLng = data['center_lng'];
    room!.currentRadius = data['current_radius'];
    room!.targetRadius = data['target_radius'];
    final syncedVirtual = data['is_virtual_mode'] as bool?;
    if (syncedVirtual != null && syncedVirtual != room!.zoneConfig.isVirtualMode) {
      room!.zoneConfig = ZoneConfig(
        initialRadiusMeters: room!.zoneConfig.initialRadiusMeters,
        finalRadiusMeters: room!.zoneConfig.finalRadiusMeters,
        totalZones: room!.zoneConfig.totalZones,
        waitDuration: room!.zoneConfig.waitDuration,
        shrinkDuration: room!.zoneConfig.shrinkDuration,
        baseDamagePerSecond: room!.zoneConfig.baseDamagePerSecond,
        hunterCount: room!.zoneConfig.hunterCount,
        randomizeHunters: room!.zoneConfig.randomizeHunters,
        hunterVisibility: room!.zoneConfig.hunterVisibility,
        customCutoffZone: room!.zoneConfig.customCutoffZone,
        isVirtualMode: syncedVirtual,
      );
      if (syncedVirtual && me != null) {
        // Place joining player inside the virtual arena
        final rng = Random();
        final angle = rng.nextDouble() * 2 * pi;
        final dist = rng.nextDouble() * (room!.zoneConfig.initialRadiusMeters * 0.45);
        me!.lat = virtualOriginLat + (dist * cos(angle)) / 111320.0;
        me!.lng = virtualOriginLng +
            (dist * sin(angle)) / (111320.0 * cos(virtualOriginLat * pi / 180.0));
      }
    }
    if (data['phase_start_time'] != null) {
      room!.phaseStartTime = DateTime.parse(data['phase_start_time']);
    }
    notifyListeners();
  }

  /// Moves the player inside the Virtual 3D Arena using meter deltas from joystick
  void moveVirtualPlayerByMeters(double dxEastMeters, double dzSouthMeters) {
    if (me == null || !me!.isAlive || !isVirtualMode) return;
    final dLat = -dzSouthMeters / 111320.0;
    final dLng = dxEastMeters / (111320.0 * cos(virtualOriginLat * pi / 180.0));
    me!.lat += dLat;
    me!.lng += dLng;
    _checkPickups();
    _checkProximities();
    _broadcastLocationIfNeeded();
    notifyListeners();
  }

  /// Evaluate if any player is in tag/revive range or nearby radar range
  void _checkProximities() {
    if (me == null || me!.isSpectator) {
      targetedPlayerForAction = null;
      nearestTargetDistance = null;
      nearestTargetName = null;
      isBleTagDetected = false;
      isShadowInDangerTagRange = false;
      nearestHunterDistance = null;
      return;
    }

    final hasValidMyGps = !(me!.lat == 0.0 && me!.lng == 0.0);
    final previousTarget = targetedPlayerForAction;
    final wasInDangerTagRange = isShadowInDangerTagRange;
    targetedPlayerForAction = null;
    nearestTargetDistance = null;
    nearestTargetName = null;
    isBleTagDetected = false;
    isShadowInDangerTagRange = false;
    nearestHunterDistance = null;

    double closestDist = double.infinity;
    double closestHunterDist = double.infinity;
    Player? closestActionTarget;
    bool nearbyAlert = false;
    bool shadowInDanger = false;

    for (final other in otherPlayers.values) {
      final hasValidOtherGps = !(other.lat == 0.0 && other.lng == 0.0);
      final bleDist = _bleProximity.getEstimatedDistanceMeters(other.id);
      final bleTagLocked = _bleProximity.isWithinTagRange(other.id);
      final bleNearby = _bleProximity.isNearby(other.id);

      double? gpsDist;
      if (hasValidMyGps && hasValidOtherGps) {
        gpsDist = ProximityDetector.getDistance(me!, other);
      }

      if (bleDist == null && gpsDist == null) continue;

      // Combine BLE RSSI and GPS: BLE is much more accurate at 1-2m indoors/outdoors
      final double effectiveDist = (bleDist != null && gpsDist != null)
          ? min(bleDist, gpsDist)
          : (bleDist ?? gpsDist!);

      final bool inTagRange = bleTagLocked ||
          (gpsDist != null && gpsDist <= ProximityDetector.tagThresholdMeters);
      final bool inNearbyRange = bleNearby ||
          (gpsDist != null && gpsDist <= ProximityDetector.nearbyThresholdMeters);

      if (me!.isHunter && other.isShadow && other.isAlive) {
        if (effectiveDist < closestDist) {
          closestDist = effectiveDist;
          nearestTargetDistance = effectiveDist;
          nearestTargetName = other.nickname;
        }
        if (inTagRange && (closestActionTarget == null || effectiveDist <= closestDist)) {
          closestActionTarget = other;
        } else if (inNearbyRange) {
          nearbyAlert = true;
        }
      } else if (me!.isShadow && me!.isAlive) {
        if (other.isShadow && other.isDowned) {
          if (effectiveDist < closestDist) {
            closestDist = effectiveDist;
            nearestTargetDistance = effectiveDist;
            nearestTargetName = other.nickname;
          }
          if (inTagRange && (closestActionTarget == null || effectiveDist <= closestDist)) {
            closestActionTarget = other;
          }
        } else if (other.isHunter) {
          if (effectiveDist < closestHunterDist) {
            closestHunterDist = effectiveDist;
            nearestHunterDistance = effectiveDist;
          }
          if (inTagRange) {
            shadowInDanger = true;
          } else if (inNearbyRange) {
            nearbyAlert = true;
          }
        }
      }
    }

    isShadowInDangerTagRange = shadowInDanger;

    if (shadowInDanger) {
      HapticFeedback.heavyImpact();
      HapticFeedback.vibrate();
      if (!wasInDangerTagRange) {
        SoundEffectsService().playZoneWarning();
        addFeedEvent("🚨 HUNTER IN TAGGING RANGE! RUN!", Icons.warning_rounded, Colors.redAccent);
      }
    }

    if (closestActionTarget != null) {
      targetedPlayerForAction = closestActionTarget.id;
      isBleTagDetected = _bleProximity.isWithinTagRange(closestActionTarget.id);
    } else if (nearbyAlert && !shadowInDanger) {
      HapticFeedback.selectionClick();
    }

    // Heavy tactile jolt when entering physical strike/revive range!
    if (previousTarget == null && targetedPlayerForAction != null) {
      HapticFeedback.heavyImpact();
    }
  }

  /// Pickup collection within 5 meters
  void _checkPickups() {
    if (me == null || !me!.isAlive || me!.isSpectator) return;

    for (final item in pickups) {
      if (item.isCollected) continue;

      final dist = ZoneEngine.calculateDistanceMeters(
        LatLngCoord(me!.lat, me!.lng),
        LatLngCoord(item.lat, item.lng),
      );

      if (dist <= 5.0) {
        if (item.type == PickupType.hunterBooster) {
          if (!me!.isHunter) continue; // Hunter-only item!
          item.isCollected = true;
          _realtime.broadcastPickupCollected(pickupId: item.id, collectorId: me!.id);
          me!.hp = (me!.hp + 50).clamp(0, 100);
          addFeedEvent("${me!.nickname} collected Hunter Booster (+50 HP)!", Icons.bolt, Colors.orangeAccent);
        } else if (item.type == PickupType.ghostCloak) {
          if (!me!.isHunter) continue; // Hunter-only item!
          item.isCollected = true;
          _realtime.broadcastPickupCollected(pickupId: item.id, collectorId: me!.id);
          me!.ghostUntil = DateTime.now().add(const Duration(minutes: 3));
          _realtime.broadcastHunterGhosted(
            hunterId: me!.id,
            hunterName: me!.nickname,
            durationSec: 180,
          );
        } else if (item.type == PickupType.extraLife) {
          if (!me!.isShadow) continue; // Shadow-only item!
          item.isCollected = true;
          _realtime.broadcastPickupCollected(pickupId: item.id, collectorId: me!.id);
          me!.extraLives += 1;
        } else if (item.type == PickupType.healthDrink) {
          if (!me!.isShadow) continue; // Shadow-only item!
          item.isCollected = true;
          _realtime.broadcastPickupCollected(pickupId: item.id, collectorId: me!.id);
          myHealthSupplementsCount++;
          HapticFeedback.lightImpact();
          SoundEffectsService().playPickupStored();
          addFeedEvent("${me!.nickname} stored Health Supplement in Backup! 🎒", Icons.backpack, Colors.greenAccent);
        } else if (item.type == PickupType.flareGun) {
          if (!me!.isShadow) continue; // Flare Gun is visible and usable strictly by Shadows!
          item.isCollected = true;
          _realtime.broadcastPickupCollected(pickupId: item.id, collectorId: me!.id);
          myFlareGunCount++;
          SoundEffectsService().playPickupStored();
          addFeedEvent("${me!.nickname} found a Flare Gun! (Can call Airdrop)", Icons.fireplace, Colors.deepOrangeAccent);
        } else {
          item.isCollected = true;
          _realtime.broadcastPickupCollected(pickupId: item.id, collectorId: me!.id);
        }

        notifyListeners();
        break;
      }
    }
  }

  /// Send a message in your team's private group chat
  void sendTeamChat(String text) {
    if (me == null || text.trim().isEmpty) return;
    final msg = ChatMessage(
      id: 'chat_${DateTime.now().millisecondsSinceEpoch}_${teamMessages.length}',
      senderId: me!.id,
      senderName: me!.nickname,
      team: me!.role,
      text: text.trim(),
    );

    teamMessages.add(msg);
    _realtime.broadcastTeamMessage(msg);
    notifyListeners();
  }

  void markChatAsRead() {
    unreadChatCount = 0;
    isChatSheetOpen = true;
    notifyListeners();
  }

  void setChatSheetClosed() {
    isChatSheetOpen = false;
    notifyListeners();
  }

  /// Hunter executes Tag
  void executeTag() {
    if (me == null || !me!.isHunter || targetedPlayerForAction == null) return;
    final targetId = targetedPlayerForAction!;

    // Vibrate Hunter's mobile & play tag SFX on successful tag
    HapticFeedback.heavyImpact();
    HapticFeedback.vibrate();
    SoundEffectsService().playTagHit();
    tagsLanded++;

    _realtime.broadcastTag(hunterId: me!.id, targetShadowId: targetId);

    // Immediately remove tagged player from active game & mark as Observer locally
    final targetName = otherPlayers[targetId]?.nickname ?? 'Runner';
    if (otherPlayers.containsKey(targetId)) {
      final tagged = otherPlayers[targetId]!;
      otherPlayers[targetId] = Player(
        id: tagged.id,
        nickname: tagged.nickname,
        role: PlayerRole.spectator,
        isHost: tagged.isHost,
        status: PlayerStatus.eliminated,
        hp: 0,
        extraLives: 0,
        lat: tagged.lat,
        lng: tagged.lng,
      );
    }
    addFeedEvent("$targetName was tagged by ${me!.nickname} & is now Observer!", Icons.remove_red_eye, Colors.cyanAccent);

    targetedPlayerForAction = null;
    _checkProximities();
    _checkWinConditions();
    notifyListeners();
  }

  /// Shadow channels 5-second Revive
  void startReviveChannel() {
    if (me == null || !me!.isShadow || targetedPlayerForAction == null) return;
    final targetId = targetedPlayerForAction!;

    _reviveTimer?.cancel();
    _reviveTimer = ProximityDetector.startReviveChannel(
      onProgress: (p) {
        reviveProgress = p;
        notifyListeners();
      },
      onCompleted: () {
        reviveProgress = 0.0;
        _realtime.broadcastRevive(targetShadowId: targetId, reviverId: me!.id);
        notifyListeners();
      },
      isStillInRange: () => targetedPlayerForAction == targetId,
    );
  }

  void cancelReviveChannel() {
    _reviveTimer?.cancel();
    reviveProgress = 0.0;
    notifyListeners();
  }

  /// Use a stored Health Supplement (+50 HP) from Backup Inventory
  bool useHealthSupplement() {
    if (me == null || !me!.isShadow || !me!.isAlive || myHealthSupplementsCount <= 0) {
      return false;
    }
    if (me!.hp >= 100) {
      return false;
    }
    myHealthSupplementsCount--;
    supplementsUsed++;
    me!.hp = (me!.hp + 50).clamp(0, 100);
    HapticFeedback.mediumImpact();
    SoundEffectsService().playHealChime();
    addFeedEvent("${me!.nickname} used Backup Supplement (+50 HP)!", Icons.local_drink, Colors.greenAccent);
    notifyListeners();
    return true;
  }

  /// Shadow triggers the Flare Gun to call a supply plane airdrop
  void fireFlareGun() {
    if (me == null || !me!.isShadow || !me!.isAlive || myFlareGunCount <= 0 || room == null) return;
    myFlareGunCount--;

    final dropPoint = LatLngCoord(me!.lat, me!.lng);
    final flightPath = ZoneEngine.calculatePlaneFlightPath(
      dropLocation: dropPoint,
      zoneRadiusMeters: room!.currentRadius,
    );

    final airdrop = AirdropEvent(
      id: 'airdrop_${DateTime.now().millisecondsSinceEpoch}',
      callerId: me!.id,
      callerName: me!.nickname,
      dropLat: dropPoint.lat,
      dropLng: dropPoint.lng,
      planeStartLat: flightPath[0].lat,
      planeStartLng: flightPath[0].lng,
      planeEndLat: flightPath[1].lat,
      planeEndLng: flightPath[1].lng,
      firedAt: DateTime.now(),
    );

    activeAirdrop = airdrop;
    flareAlertCallerName = me!.nickname;
    showFlareAlertSplash = true;

    // Broadcast event across channel to ALL players (Hunters and Shadows)
    _realtime.broadcastFlareFired(airdrop);

    addFeedEvent(
      "${me!.nickname} fired a FLARE GUN! Supply plane incoming!",
      Icons.fireplace,
      Colors.deepOrangeAccent,
    );

    _flareAlertDismissTimer?.cancel();
    _flareAlertDismissTimer = Timer(const Duration(seconds: 5), () {
      showFlareAlertSplash = false;
      notifyListeners();
    });

    notifyListeners();
  }

  /// Loot the airdrop supply crate when within 5 meters
  void lootAirdrop() {
    if (activeAirdrop == null || activeAirdrop!.isLooted || me == null || !me!.isAlive) return;
    activeAirdrop!.isLooted = true;
    activeAirdrop!.lootedByName = me!.nickname;
    canLootAirdrop = false;

    // Airdrop rewards: Full Health + Extra Life Totem + 1 Hunter Gun (2m expiry)!
    me!.hp = 100;
    if (me!.isShadow) {
      me!.extraLives += 1;
      myHunterGunCount += 1;
      hunterGunExpiresAt = DateTime.now().add(const Duration(minutes: 2));
    }

    _realtime.broadcastAirdropLooted(activeAirdrop!.id, me!.nickname);
    addFeedEvent(
      "${me!.nickname} looted Supply Drop (+100 HP, Shield & Hunter Gun 2m 🔫)!",
      Icons.inventory_2,
      Colors.amberAccent,
    );
    notifyListeners();
  }

  /// Shadow fires the Airdrop Hunter Gun at the nearest alive Hunter within 25m (-50 HP)
  bool fireHunterGun() {
    if (me == null || !me!.isShadow || !me!.isAlive || !hasHunterGun) {
      return false;
    }

    Player? closestHunter;
    double bestDist = double.infinity;
    final hasValidMyGps = !(me!.lat == 0.0 && me!.lng == 0.0);

    for (final other in otherPlayers.values) {
      if (!other.isHunter || !other.isAlive) continue;
      final bleDist = _bleProximity.getEstimatedDistanceMeters(other.id);
      double? gpsDist;
      if (hasValidMyGps && !(other.lat == 0.0 && other.lng == 0.0)) {
        gpsDist = ProximityDetector.getDistance(me!, other);
      }
      if (bleDist == null && gpsDist == null) continue;
      final dist = (bleDist != null && gpsDist != null)
          ? min(bleDist, gpsDist)
          : (bleDist ?? gpsDist!);
      if (dist <= 25.0 && dist < bestDist) {
        bestDist = dist;
        closestHunter = other;
      }
    }

    if (closestHunter == null) return false;

    myHunterGunCount--;
    if (myHunterGunCount <= 0) {
      hunterGunExpiresAt = null;
    }
    HapticFeedback.heavyImpact();
    SoundEffectsService().playTagHit();

    _realtime.broadcastHunterShot(
      shooterId: me!.id,
      targetHunterId: closestHunter.id,
      damage: 50,
    );

    closestHunter.hp = (closestHunter.hp - 50).clamp(0, 100);
    if (closestHunter.hp <= 0) {
      closestHunter.status = PlayerStatus.eliminated;
    }
    addFeedEvent(
      "🔫 ${me!.nickname} shot ${closestHunter.nickname} (-50 HP)!",
      Icons.gps_fixed,
      Colors.redAccent,
    );

    _checkWinConditions();
    notifyListeners();
    return true;
  }

  /// Fires MK14 DMR in Virtual 3D Mode; applies damage if an opponent was hit
  void fireMk14AtOpponent(String? targetPlayerId, {int damage = 35}) {
    if (me == null || !me!.isAlive) return;
    HapticFeedback.lightImpact();
    SoundEffectsService().playTagHit();

    if (targetPlayerId == null || !otherPlayers.containsKey(targetPlayerId)) {
      return;
    }

    final target = otherPlayers[targetPlayerId]!;
    if (!target.isAlive) return;

    _realtime.broadcastHunterShot(
      shooterId: me!.id,
      targetHunterId: target.id,
      damage: damage,
    );

    target.hp = (target.hp - damage).clamp(0, 100);
    if (target.hp <= 0) {
      target.status = PlayerStatus.eliminated;
      tagsLanded++;
    }
    addFeedEvent(
      "🎯 ${me!.nickname} hit ${target.nickname} with MK14 (-$damage HP)!",
      Icons.gps_fixed,
      Colors.amberAccent,
    );

    _checkWinConditions();
    notifyListeners();
  }

  void _handleSelfTagged({String? hunterName}) {
    if (me == null) return;

    // Vibrate Shadow's mobile & play tag SFX when tagged
    HapticFeedback.heavyImpact();
    HapticFeedback.vibrate();
    SoundEffectsService().playTagHit();

    // Remove tagged player from active match & convert to Observer
    _bleProximity.stop();
    me = Player(
      id: me!.id,
      nickname: me!.nickname,
      role: PlayerRole.spectator,
      isHost: me!.isHost,
      status: PlayerStatus.alive,
      hp: 0,
      extraLives: 0,
      lat: me!.lat,
      lng: me!.lng,
    );
    targetedPlayerForAction = null;
    nearestTargetDistance = null;
    nearestTargetName = null;
    isBleTagDetected = false;
    isOutsideZone = false;

    _realtime.broadcastPlayerEliminated(
      playerId: me!.id,
      playerName: me!.nickname,
      reason: 'HUNTER_TAGGED',
    );
    _realtime.broadcastLocation(me!);
    addFeedEvent(
      "Tagged by ${hunterName ?? 'Tagger'}! Switched to Observer mode.",
      Icons.remove_red_eye,
      Colors.amberAccent,
    );
  }

  void _handleSelfDowned() {
    if (me == null) return;
    me!.downedAt = DateTime.now();
    me!.status = PlayerStatus.downed;
    me!.hp = 0;
    _realtime.broadcastShadowKnockedOut(
      shadowId: me!.id,
      shadowName: me!.nickname,
      lat: me!.lat,
      lng: me!.lng,
      reason: 'ZONE_STORM',
    );
    addFeedEvent("${me!.nickname} was knocked out outside the zone", Icons.warning_amber_rounded, Colors.orangeAccent);
  }

  void _checkWinConditions() {
    if (room == null || room!.status != GameStatus.active) return;

    // Condition 0: All Hunters eliminated/died in storm -> Shadows win!
    if (aliveHuntersCount == 0 && hunterCount > 0) {
      room!.status = GameStatus.finished;
      room!.winningTeam = 'SHADOWS';
      _gameLoopTimer?.cancel();
      SoundEffectsService().playVictory();
      notifyListeners();
      return;
    }

    // Condition 1: Hunter eliminates all shadows
    if (aliveShadowsCount == 0 && shadowCount > 0) {
      room!.status = GameStatus.finished;
      room!.winningTeam = 'HUNTER';
      _gameLoopTimer?.cancel();
      SoundEffectsService().playVictory();
      notifyListeners();
      return;
    }

    // Condition 2: Final Zone timeout -> Shadows win!
    if (room!.isFinalZone && !room!.isShrinking && room!.phaseStartTime != null) {
      final elapsed = DateTime.now().difference(room!.phaseStartTime!);
      if (elapsed >= room!.zoneConfig.waitDuration) {
        room!.status = GameStatus.finished;
        room!.winningTeam = 'SHADOWS';
        _gameLoopTimer?.cancel();
        notifyListeners();
      }
    }
  }

  /// Allows an eliminated player to switch to Spectator mode to observe remaining players
  void switchToSpectatorView() {
    if (me == null) return;
    me = Player(
      id: me!.id,
      nickname: me!.nickname,
      role: PlayerRole.spectator,
      isHost: me!.isHost,
      status: PlayerStatus.eliminated,
      hp: 0,
      extraLives: 0,
      lat: me!.lat,
      lng: me!.lng,
    );
    notifyListeners();
  }

  /// Starts active monitoring of the device's Bluetooth adapter state.
  /// Anti-cheat enforcement: If any active player disables Bluetooth during the match,
  /// they are immediately eliminated and this event is broadcast to all participants.
  void _startBluetoothMonitoring() {
    _bluetoothSub?.cancel();
    _bluetoothSub = BluetoothGuardian().listenForDisconnect(
      onDisabled: () {
        _handleBluetoothDisconnection();
      },
    );
  }

  void _handleBluetoothDisconnection() {
    // Only eliminate active players in an ongoing match who are alive or downed and not spectators
    if (isInGame && me != null && !me!.isSpectator && !me!.isEliminated) {
      debugPrint('[Anti-Cheat] Bluetooth turned off mid-match! Eliminating player ${me!.nickname}');
      me!.status = PlayerStatus.eliminated;
      myEliminationReason = 'BLUETOOTH_DISABLED';

      // 1. Broadcast elimination to all players in the room
      _realtime.broadcastPlayerEliminated(
        playerId: me!.id,
        playerName: me!.nickname,
        reason: 'BLUETOOTH_DISABLED',
      );

      // 2. Add to local feed
      addFeedEvent(
        "${me!.nickname} was eliminated (Bluetooth turned off!)",
        Icons.bluetooth_disabled,
        Colors.red.shade900,
      );

      _checkWinConditions();
      notifyListeners();
    }
  }

  /// Developer / Testing helper to simulate Bluetooth being turned off mid-game
  void simulateBluetoothDisconnection() {
    BluetoothGuardian().simulateBluetoothState(false);
    _handleBluetoothDisconnection();
  }

  /// Cleanly leaves the active room and resets timers/streams without destroying the provider
  void leaveRoom() {
    if (hasMatchStarted && me != null) {
      _realtime.broadcastPlayerEliminated(
        playerId: me!.id,
        playerName: me!.nickname,
        reason: 'LEFT_MATCH',
      );
    }
    _gpsSub?.cancel();
    _bluetoothSub?.cancel();
    _gameLoopTimer?.cancel();
    _reviveTimer?.cancel();
    _ghostSplashDismissTimer?.cancel();
    _flareAlertDismissTimer?.cancel();
    _hunterGunAlertTimer?.cancel();
    _knockoutPingTimer?.cancel();
    _bleProximity.stop();
    try {
      WakelockPlus.disable();
    } catch (_) {}
    _realtime.leaveRoom();

    room = null;
    me = null;
    otherPlayers.clear();
    pickups.clear();
    lobbyRoster.clear();
    feedEvents.clear();
    teamMessages.clear();
    hasMatchStarted = false;
    isOutsideZone = false;
    _wasOutsideZone = false;
    targetedPlayerForAction = null;
    nearestTargetDistance = null;
    nearestTargetName = null;
    isBleTagDetected = false;
    isShadowInDangerTagRange = false;
    nearestHunterDistance = null;
    _gameLoopTickCount = 0;
    _lastBroadcastLat = null;
    _lastBroadcastLng = null;
    _lastBroadcastAt = null;
    _lastBroadcastStatus = null;
    _lastBroadcastRole = null;
    activeAirdrop = null;
    activeKnockoutPing = null;
    myFlareGunCount = 0;
    myHealthSupplementsCount = 0;
    myHunterGunCount = 0;
    hunterGunExpiresAt = null;
    showHunterGunAlert = false;
    hunterGunAlertShadowName = null;
    matchStartTime = null;
    tagsLanded = 0;
    supplementsUsed = 0;
    unreadChatCount = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _gpsSub?.cancel();
    _bluetoothSub?.cancel();
    _gameLoopTimer?.cancel();
    _reviveTimer?.cancel();
    _ghostSplashDismissTimer?.cancel();
    _flareAlertDismissTimer?.cancel();
    _hunterGunAlertTimer?.cancel();
    _knockoutPingTimer?.cancel();
    _bleProximity.stop();
    try {
      WakelockPlus.disable();
    } catch (_) {}
    _realtime.leaveRoom();
    super.dispose();
  }
}
