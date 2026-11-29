import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/player.dart';
import '../models/chat_message.dart';
import '../models/airdrop.dart';

class _QueuedBroadcast {
  final String event;
  final Map<String, dynamic> payload;
  _QueuedBroadcast(this.event, this.payload);
}

class GameRealtimeService {
  final SupabaseClient supabase = Supabase.instance.client;
  RealtimeChannel? _roomChannel;
  bool isConnected = false;
  final List<_QueuedBroadcast> _pendingCriticalEvents = [];
  Timer? _retryTimer;
  VoidCallback? onConnectionChanged;

  // Event Callbacks
  Function(Player updatedPlayer)? onPlayerLocationReceived;
  Function(String hunterId, String targetId)? onPlayerTagged;
  Function(String targetId, String reviverId)? onPlayerRevived;
  Function(String pickupId, String collectorId)? onPickupCollected;
  Function(List<dynamic> pickupsData)? onPickupsSynced;
  Function(Map<String, dynamic> zonePayload)? onZoneSyncReceived;
  Function(List<Map<String, dynamic>> presenceState)? onRosterUpdated;
  Function(Map<String, dynamic>? roleAssignments)? onMatchStarted;
  Function(String hunterId, String hunterName, int durationSec)? onHunterGhosted;
  Function(String shadowId, String shadowName, double lat, double lng, String reason, String? hunterName)? onShadowKnockedOut;
  Function(String playerId, String playerName, String reason)? onPlayerEliminated;
  Function(ChatMessage message)? onTeamMessageReceived;
  Function(AirdropEvent airdrop)? onFlareFired;
  Function(String airdropId, String looterName)? onAirdropLooted;
  Function(String shooterId, String targetHunterId, int damage)? onHunterShot;

  /// Connect to the game room
  Future<void> joinRoom({
    required String roomId,
    required Player me,
  }) async {
    _roomChannel = supabase.channel(
      'zone_hunter_$roomId',
      opts: const RealtimeChannelConfig(ack: false),
    );

    // 1. Listen to GPS location updates
    _roomChannel!.onBroadcast(
      event: 'location_update',
      callback: (payload) {
        if (payload['id'] != me.id) {
          final player = Player.fromJson(payload);
          onPlayerLocationReceived?.call(player);
        }
      },
    );

    // 2. Listen to 1-meter Tag events
    _roomChannel!.onBroadcast(
      event: 'player_tagged',
      callback: (payload) {
        onPlayerTagged?.call(payload['hunter_id'], payload['target_id']);
      },
    );

    // 3. Listen to Revive events
    _roomChannel!.onBroadcast(
      event: 'player_revived',
      callback: (payload) {
        onPlayerRevived?.call(payload['target_id'], payload['reviver_id']);
      },
    );

    // 4. Listen to Pickup collection
    _roomChannel!.onBroadcast(
      event: 'pickup_collected',
      callback: (payload) {
        onPickupCollected?.call(payload['pickup_id'], payload['collector_id']);
      },
    );

    // 5. Listen to Full Pickups Initial Sync (From Host)
    _roomChannel!.onBroadcast(
      event: 'pickups_sync',
      callback: (payload) {
        if (payload['items'] != null) {
          onPickupsSynced?.call(payload['items'] as List<dynamic>);
        }
      },
    );

    // 6. Listen to Zone transitions (Host sync)
    _roomChannel!.onBroadcast(
      event: 'zone_sync',
      callback: (payload) {
        onZoneSyncReceived?.call(payload);
      },
    );

    // 7. Listen to Match Started trigger from Host (with optional role assignments)
    _roomChannel!.onBroadcast(
      event: 'match_started',
      callback: (payload) {
        final roles = payload['roles'] != null ? Map<String, dynamic>.from(payload['roles'] as Map) : null;
        onMatchStarted?.call(roles);
      },
    );

    // 8. Listen to Hunter Ghosted / Invisibility Cloak activation
    _roomChannel!.onBroadcast(
      event: 'hunter_ghosted',
      callback: (payload) {
        onHunterGhosted?.call(
          payload['hunter_id'] as String,
          payload['hunter_name'] as String,
          (payload['duration_sec'] as num).toInt(),
        );
      },
    );

    // 9. Listen to Shadow Knocked Out
    _roomChannel!.onBroadcast(
      event: 'shadow_knocked_out',
      callback: (payload) {
        onShadowKnockedOut?.call(
          payload['shadow_id'] as String,
          payload['shadow_name'] as String,
          (payload['lat'] as num).toDouble(),
          (payload['lng'] as num).toDouble(),
          payload['reason'] as String,
          payload['hunter_name'] as String?,
        );
      },
    );

    // 10. Listen to Permanent Elimination (Bleed-out)
    _roomChannel!.onBroadcast(
      event: 'player_eliminated',
      callback: (payload) {
        onPlayerEliminated?.call(
          payload['player_id'] as String,
          payload['player_name'] as String,
          payload['reason'] as String,
        );
      },
    );

    // 11. Listen to Team Chat Messages
    _roomChannel!.onBroadcast(
      event: 'team_chat',
      callback: (payload) {
        final msg = ChatMessage.fromJson(Map<String, dynamic>.from(payload));
        onTeamMessageReceived?.call(msg);
      },
    );

    // 12. Listen to Flare Gun Fired (Airdrop Supply Plane incoming)
    _roomChannel!.onBroadcast(
      event: 'flare_fired',
      callback: (payload) {
        final airdrop = AirdropEvent.fromJson(Map<String, dynamic>.from(payload));
        onFlareFired?.call(airdrop);
      },
    );

    // 13. Listen to Airdrop Crate Looted
    _roomChannel!.onBroadcast(
      event: 'airdrop_looted',
      callback: (payload) {
        onAirdropLooted?.call(
          payload['airdrop_id'] as String,
          payload['looter_name'] as String,
        );
      },
    );

    // 14. Listen to Hunter Killing Gun Shot (reduces Hunter HP by 50)
    _roomChannel!.onBroadcast(
      event: 'hunter_shot',
      callback: (payload) {
        onHunterShot?.call(
          payload['shooter_id'] as String,
          payload['target_hunter_id'] as String,
          (payload['damage'] as num?)?.toInt() ?? 50,
        );
      },
    );

    // 7. Listen to Player Presence (Joins/Leaves)
    _roomChannel!.onPresenceSync((_) {
      final state = _roomChannel!.presenceState();
      final List<Map<String, dynamic>> roster = [];
      for (final client in state) {
        for (final presence in client.presences) {
          roster.add(presence.payload);
        }
      }
      onRosterUpdated?.call(roster);
    });

    final subscribeCompleter = Completer<void>();
    _roomChannel!.subscribe((status, [error]) {
      final connected = status == RealtimeSubscribeStatus.subscribed;
      if (isConnected != connected) {
        isConnected = connected;
        onConnectionChanged?.call();
      }
      if (connected) {
        if (!subscribeCompleter.isCompleted) {
          subscribeCompleter.complete();
        }
        _flushPendingCriticalEvents();
      }
    });

    try {
      await subscribeCompleter.future.timeout(const Duration(seconds: 4));
    } catch (_) {}

    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (isConnected && _pendingCriticalEvents.isNotEmpty) {
        _flushPendingCriticalEvents();
      }
    });

    // Check capacity & existing host from Presence
    final presenceState = _roomChannel!.presenceState();
    int currentCount = 0;
    bool hasExistingHost = false;
    for (final client in presenceState) {
      currentCount += client.presences.length;
      for (final presence in client.presences) {
        if (presence.payload['is_host'] == true &&
            presence.payload['id'] != me.id) {
          hasExistingHost = true;
        }
      }
    }

    if (currentCount >= 40) {
      await _roomChannel!.unsubscribe();
      throw Exception("Room is full! Maximum 40 players allowed.");
    }

    if (me.isHost && hasExistingHost) {
      await _roomChannel!.unsubscribe();
      throw Exception("This room already has a Host! Hosting is disabled for other players.");
    }

    // Track self in presence
    await _roomChannel!.track(me.toJson());
  }

  void _sendCritical(String event, Map<String, dynamic> payload) {
    if (_roomChannel == null || !isConnected) {
      if (_pendingCriticalEvents.length < 30) {
        _pendingCriticalEvents.add(_QueuedBroadcast(event, payload));
      }
      return;
    }
    try {
      _roomChannel!.sendBroadcastMessage(event: event, payload: payload);
    } catch (_) {
      if (_pendingCriticalEvents.length < 30) {
        _pendingCriticalEvents.add(_QueuedBroadcast(event, payload));
      }
    }
  }

  void _flushPendingCriticalEvents() {
    if (_roomChannel == null || !isConnected || _pendingCriticalEvents.isEmpty) return;
    final batch = List<_QueuedBroadcast>.from(_pendingCriticalEvents);
    _pendingCriticalEvents.clear();
    for (final item in batch) {
      try {
        _roomChannel!.sendBroadcastMessage(event: item.event, payload: item.payload);
      } catch (_) {
        _pendingCriticalEvents.add(item);
      }
    }
  }

  /// Broadcast compact live GPS coordinates (~60% smaller payload for weak internet)
  void broadcastLocation(Player me) {
    if (_roomChannel == null || !isConnected) return;
    _roomChannel!.sendBroadcastMessage(
      event: 'location_update',
      payload: {
        'id': me.id,
        'nickname': me.nickname,
        'role': me.role.name,
        'status': me.status.name,
        'hp': me.hp,
        'lat': double.parse(me.lat.toStringAsFixed(6)),
        'lng': double.parse(me.lng.toStringAsFixed(6)),
        if (me.ghostUntil != null) 'ghost_until': me.ghostUntil!.toIso8601String(),
      },
    );
  }

  /// Broadcast a successful tag (queued if offline/weak net)
  void broadcastTag({required String hunterId, required String targetShadowId}) {
    _sendCritical('player_tagged', {'hunter_id': hunterId, 'target_id': targetShadowId});
  }

  /// Broadcast a successful revive
  void broadcastRevive({required String targetShadowId, required String reviverId}) {
    _sendCritical('player_revived', {'target_id': targetShadowId, 'reviver_id': reviverId});
  }

  /// Broadcast pickup collection (removes item for everyone)
  void broadcastPickupCollected({required String pickupId, required String collectorId}) {
    _sendCritical('pickup_collected', {'pickup_id': pickupId, 'collector_id': collectorId});
  }

  /// Broadcast full list of placed pickups to all players
  void broadcastPickupsSync(List<Map<String, dynamic>> itemsJson) {
    _sendCritical('pickups_sync', {'items': itemsJson});
  }

  /// Host broadcasts zone state (phase, shrinking state, radius, center)
  void broadcastZoneState(Map<String, dynamic> zonePayload) {
    _sendCritical('zone_sync', zonePayload);
  }

  /// Host triggers match start for all joined players (with optional role assignments)
  void broadcastMatchStarted({Map<String, String>? roleAssignments}) {
    _roomChannel?.sendBroadcastMessage(
      event: 'match_started',
      payload: {'roles': roleAssignments ?? {}},
    );
  }

  /// Broadcast that a Hunter has claimed the Ghost Cloak
  void broadcastHunterGhosted({
    required String hunterId,
    required String hunterName,
    int durationSec = 180,
  }) {
    _roomChannel?.sendBroadcastMessage(
      event: 'hunter_ghosted',
      payload: {
        'hunter_id': hunterId,
        'hunter_name': hunterName,
        'duration_sec': durationSec,
      },
    );
  }

  /// Broadcast that a Shadow has been knocked out (notifies Hunters with 3s ping + Killfeed)
  void broadcastShadowKnockedOut({
    required String shadowId,
    required String shadowName,
    required double lat,
    required double lng,
    required String reason, // 'HUNTER_TAGGED' or 'ZONE_STORM'
    String? hunterName,
  }) {
    _roomChannel?.sendBroadcastMessage(
      event: 'shadow_knocked_out',
      payload: {
        'shadow_id': shadowId,
        'shadow_name': shadowName,
        'lat': lat,
        'lng': lng,
        'reason': reason,
        'hunter_name': hunterName,
      },
    );
  }

  /// Broadcast that a player has been permanently eliminated (e.g. bleed-out timer expired)
  void broadcastPlayerEliminated({
    required String playerId,
    required String playerName,
    required String reason,
  }) {
    _roomChannel?.sendBroadcastMessage(
      event: 'player_eliminated',
      payload: {
        'player_id': playerId,
        'player_name': playerName,
        'reason': reason,
      },
    );
  }

  /// Broadcast a team-isolated chat message
  void broadcastTeamMessage(ChatMessage message) {
    _roomChannel?.sendBroadcastMessage(
      event: 'team_chat',
      payload: message.toJson(),
    );
  }

  /// Broadcast that a Flare Gun was fired (calls supply plane & alerts all players)
  void broadcastFlareFired(AirdropEvent airdrop) {
    _roomChannel?.sendBroadcastMessage(
      event: 'flare_fired',
      payload: airdrop.toJson(),
    );
  }

  /// Broadcast that an airdrop crate was opened and looted
  void broadcastAirdropLooted(String airdropId, String looterName) {
    _roomChannel?.sendBroadcastMessage(
      event: 'airdrop_looted',
      payload: {
        'airdrop_id': airdropId,
        'looter_name': looterName,
      },
    );
  }

  /// Checks if a room already has an active Host in Presence
  Future<bool> checkRoomHasHost(String roomId) async {
    if (roomId.trim().isEmpty) return false;
    final probeChannel = supabase.channel('zone_hunter_${roomId.trim().toUpperCase()}');
    final completer = Completer<bool>();

    probeChannel.onPresenceSync((_) {
      if (completer.isCompleted) return;
      final state = probeChannel.presenceState();
      bool hasHost = false;
      for (final client in state) {
        for (final presence in client.presences) {
          if (presence.payload['is_host'] == true) {
            hasHost = true;
            break;
          }
        }
        if (hasHost) break;
      }
      completer.complete(hasHost);
    });

    probeChannel.subscribe((status, [error]) {
      if (status == RealtimeSubscribeStatus.channelError ||
          status == RealtimeSubscribeStatus.timedOut) {
        if (!completer.isCompleted) completer.complete(false);
      }
    });

    bool result = false;
    try {
      result = await completer.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => false,
      );
    } catch (_) {
      result = false;
    } finally {
      try {
        await supabase.removeChannel(probeChannel);
      } catch (_) {}
    }
    return result;
  }

  /// Broadcast that a Shadow fired the Airdrop Hunter Gun (-50 HP)
  void broadcastHunterShot({
    required String shooterId,
    required String targetHunterId,
    int damage = 50,
  }) {
    _sendCritical('hunter_shot', {
      'shooter_id': shooterId,
      'target_hunter_id': targetHunterId,
      'damage': damage,
    });
  }

  /// Re-track self in Presence (e.g., after Host auto-migration)
  Future<void> updatePresence(Player me) async {
    if (_roomChannel == null || !isConnected) return;
    try {
      await _roomChannel!.track(me.toJson());
    } catch (_) {}
  }

  /// Disconnect and leave
  Future<void> leaveRoom() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _pendingCriticalEvents.clear();
    isConnected = false;
    if (_roomChannel != null) {
      try {
        await _roomChannel!.untrack();
      } catch (_) {}
      await supabase.removeChannel(_roomChannel!);
      _roomChannel = null;
    }
  }
}
