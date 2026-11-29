import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/player.dart';
import '../models/game_room.dart';
import '../models/pickup.dart';
import '../providers/game_state_provider.dart';
import '../services/unity_3d_service.dart';
import 'widgets/storm_overlay.dart';
import 'widgets/backup_pack_widget.dart';
import 'widgets/pulsing_effect.dart';
import 'widgets/team_chat_drawer.dart';

/// Full 3D Battle Royale Arena powered by Three.js WebGL + Flutter HUD overlays.
class Virtual3dGameScreen extends StatefulWidget {
  const Virtual3dGameScreen({super.key});

  @override
  State<Virtual3dGameScreen> createState() => _Virtual3dGameScreenState();
}

class _Virtual3dGameScreenState extends State<Virtual3dGameScreen> {
  late final WebViewController _webController;
  bool _isSceneReady = false;
  DateTime _lastPushToJs = DateTime.fromMillisecondsSinceEpoch(0);
  double _cameraYaw = 0.0;

  double get _compassBearingDeg {
    final deg = (-_cameraYaw * 180.0 / pi) % 360.0;
    return deg < 0 ? deg + 360.0 : deg;
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF070B12))
      ..addJavaScriptChannel(
        'ZoneChannel',
        onMessageReceived: (JavaScriptMessage msg) {
          try {
            final data = jsonDecode(msg.message) as Map<String, dynamic>;
            if (!mounted) return;
            final type = data['type'];
            if (type == 'move') {
              final dx = (data['dx'] as num).toDouble();
              final dz = (data['dz'] as num).toDouble();
              if (data['yaw'] != null) {
                setState(() => _cameraYaw = (data['yaw'] as num).toDouble());
              }
              context.read<GameStateProvider>().moveVirtualPlayerByMeters(dx, dz);
            } else if (type == 'heading' && data['yaw'] != null) {
              setState(() => _cameraYaw = (data['yaw'] as num).toDouble());
            } else if (type == 'fire') {
              final hitId = data['hitPlayerId'] as String?;
              final dmg = (data['damage'] as num?)?.toInt() ?? 35;
              context.read<GameStateProvider>().fireMk14AtOpponent(hitId, damage: dmg);
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _isSceneReady = true);
            _pushStateTo3d(context.read<GameStateProvider>(), force: true);
          },
        ),
      )
      ..loadFlutterAsset('assets/web/arena_3d.html');
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  (double x, double z) _toMeters(
    double lat,
    double lng,
    double centerLat,
    double centerLng,
  ) {
    final cosLat = cos(centerLat * pi / 180.0);
    final x = (lng - centerLng) * 111320.0 * cosLat;
    final z = -(lat - centerLat) * 111320.0;
    return (x, z);
  }

  void _pushStateTo3d(GameStateProvider state, {bool force = false}) {
    if (!_isSceneReady) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastPushToJs).inMilliseconds < 80) return;
    _lastPushToJs = now;

    final me = state.me;
    final room = state.room;
    if (me == null || room == null) return;

    final cLat = room.centerLat != 0.0 ? room.centerLat : GameStateProvider.virtualOriginLat;
    final cLng = room.centerLng != 0.0 ? room.centerLng : GameStateProvider.virtualOriginLng;

    final (myX, myZ) = _toMeters(me.lat, me.lng, cLat, cLng);

    final othersList = state.otherPlayers.values
        .where((p) => state.isPlayerVisibleOnMap(p))
        .map((p) {
          final (ox, oz) = _toMeters(p.lat, p.lng, cLat, cLng);
          return {'id': p.id, 'role': p.role.name, 'x': ox, 'z': oz};
        })
        .toList();

    final pickupsList = state.pickups
        .where((p) {
          if (p.isCollected && p.type != PickupType.healthDrink) return false;
          if (p.type == PickupType.flareGun && me.isHunter) return false;
          return true;
        })
        .map((p) {
          final (px, pz) = _toMeters(p.lat, p.lng, cLat, cLng);
          return {
            'id': p.id,
            'type': p.type.name,
            'collected': p.isCollected,
            'x': px,
            'z': pz,
          };
        })
        .toList();

    Map<String, dynamic>? airdropJson;
    if (state.activeAirdrop != null) {
      final ad = state.activeAirdrop!;
      final (ax, az) = _toMeters(ad.dropLat, ad.dropLng, cLat, cLng);
      final (px, pz) = _toMeters(ad.currentPlaneLat, ad.currentPlaneLng, cLat, cLng);
      airdropJson = {
        'planeFlying': ad.isPlaneFlying,
        'planeX': px,
        'planeZ': pz,
        'heading': -ad.planeHeadingRadians,
        'dropX': ax,
        'dropZ': az,
      };
    }

    final payload = {
      'roomId': room.id,
      'zoneRadius': room.currentRadius,
      'isShrinking': room.isShrinking,
      'me': {'role': me.role.name, 'x': myX, 'z': myZ},
      'others': othersList,
      'pickups': pickupsList,
      'airdrop': airdropJson,
    };

    _webController.runJavaScript('window.syncState(${jsonEncode(payload)});');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<GameStateProvider>();
    final me = state.me;
    final room = state.room;

    if (me == null || room == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pushStateTo3d(state);
    });

    return Scaffold(
      backgroundColor: const Color(0xFF070B12),
      body: Stack(
        children: [
          // 1. Fullscreen 3D Battle Royale WebGL World
          WebViewWidget(controller: _webController),

          if (!_isSceneReady)
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.purpleAccent),
                  SizedBox(height: 12),
                  Text(
                    "LOADING 3D BATTLE ARENA...",
                    style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, letterSpacing: 1.2),
                  ),
                ],
              ),
            ),

          // 2. Storm Overlay
          StormOverlay(isOutside: me.isSpectator ? false : state.isOutsideZone),

          // 3. Shadow Danger Alert
          if (me.isShadow && me.isAlive && state.isShadowInDangerTagRange)
            Positioned.fill(
              child: IgnorePointer(
                child: SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 130, left: 20, right: 20),
                      child: AnimatedEntry(
                        beginOffset: const Offset(0, -0.2),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.red.shade900.withOpacity(0.95),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.redAccent, width: 2),
                          ),
                          child: Text(
                            "HUNTER IN TAG RANGE (${state.nearestHunterDistance?.toStringAsFixed(1) ?? '<5'}m)! RUN!",
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 4. Hunter Gun Alert Banner
          if (me.isHunter && state.showHunterGunAlert)
            Positioned.fill(
              child: IgnorePointer(
                child: SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 130, left: 20, right: 20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade900.withOpacity(0.95),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.orangeAccent, width: 2),
                        ),
                        child: Text(
                          "${(state.hunterGunAlertShadowName ?? 'A Shadow').toUpperCase()} HAS THE HUNTER GUN! (-50 HP · 2m)",
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 5. Live Feed Events
          if (state.feedEvents.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: SafeArea(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 130, left: 16, right: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: state.feedEvents.take(3).map((ev) {
                          return AnimatedEntry(
                            key: ValueKey(ev.id),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 5),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF111827).withOpacity(0.9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: ev.color.withOpacity(0.6)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(ev.icon, color: ev.color, size: 14),
                                  const SizedBox(width: 6),
                                  Text(ev.message, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 6. Top-Left Compact Health Bar & Zone Status
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: _buildTopHud(state, me, room),
            ),
          ),

          // 6.2 Top-Center Compass Bar
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: _CompassBar(bearingDegrees: _compassBearingDeg),
            ),
          ),

          // 6.5 Top-Right Tactical Minimap (Tap to expand full arena map)
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 8, right: 12),
                child: GestureDetector(
                  onTap: () => _showExpandedMapDialog(context),
                  child: Container(
                    width: 108,
                    height: 108,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A).withOpacity(0.9),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: state.isOutsideZone ? Colors.redAccent : Colors.cyanAccent.withOpacity(0.75),
                        width: 1.8,
                      ),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 10),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        children: [
                          CustomPaint(
                            size: const Size(108, 108),
                            painter: _VirtualArenaMapPainter(
                              state: state,
                              toMeters: _toMeters,
                              bearingDegrees: _compassBearingDeg,
                            ),
                          ),
                          Positioned(
                            right: 4,
                            bottom: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                "MAP",
                                style: TextStyle(color: Colors.cyanAccent, fontSize: 8, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 7. Backup Pack (Top-right below minimap for Shadows)
          if (me.isShadow && me.isAlive)
            Positioned(
              right: 12,
              top: 124,
              child: BackupPackWidget(state: state),
            ),

          // 8. Team Chat Button
          if (_shouldShowChatButton(me, state))
            Positioned(
              right: 12,
              bottom: 132,
              child: FloatingActionButton.small(
                backgroundColor: Colors.cyanAccent,
                foregroundColor: Colors.black,
                onPressed: () {
                  state.markChatAsRead();
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const TeamChatDrawer(),
                  ).whenComplete(() => state.setChatSheetClosed());
                },
                child: const Icon(Icons.chat_bubble_rounded, size: 20),
              ),
            ),

          // 9. Bottom Contextual Actions (Tag / Loot / Fire Hunter Gun / Fire Flare)
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: _buildBottomActions(state, me, room),
            ),
          ),

          // 10. Game Over Summary
          if (room.status == GameStatus.finished)
            _buildGameOverBanner(context, room, me, state),
        ],
      ),
    );
  }

  Widget _buildTopHud(GameStateProvider state, Player me, GameRoom room) {
    final remainingSecs = room.zoneSecondsRemaining;
    final isUrgent = !room.isShrinking && !room.isFinalZone && remainingSecs > 0 && remainingSecs <= 20;
    final badgeColor = (room.isFinalZone || isUrgent)
        ? Colors.redAccent
        : (room.isShrinking ? Colors.orangeAccent : Colors.cyanAccent);
    final zoneText = room.isFinalZone
        ? "FINAL"
        : room.isShrinking
            ? "SHRINK ${room.zoneTimeRemainingFormatted}"
            : "Z${room.currentPhase}/${room.zoneConfig.totalZones} · ${room.zoneTimeRemainingFormatted}";

    return Container(
      width: 215,
      margin: const EdgeInsets.only(left: 12, top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withOpacity(0.88),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      me.isHunter ? Icons.track_changes : (me.isSpectator ? Icons.remove_red_eye : Icons.directions_run),
                      color: me.isHunter ? Colors.redAccent : (me.isSpectator ? Colors.amberAccent : Colors.cyanAccent),
                      size: 13,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        me.nickname.toUpperCase(),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 10),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withOpacity(isUrgent ? 0.35 : 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: badgeColor, width: isUrgent ? 1.4 : 0.8),
                ),
                child: Text(
                  zoneText,
                  style: TextStyle(color: isUrgent ? Colors.white : badgeColor, fontSize: 9, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: me.isSpectator ? 1.0 : me.hp / 100.0,
                    minHeight: 6,
                    backgroundColor: Colors.white10,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      me.isSpectator
                          ? Colors.amberAccent
                          : (me.hp > 50 ? Colors.greenAccent : (me.hp > 20 ? Colors.orangeAccent : Colors.redAccent)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                me.isSpectator ? "OBS" : "${me.hp}",
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 5),
          InkWell(
            onTap: () => Unity3DService.launchUnityArena(
              roomId: room.id,
              playerId: me.id,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.deepPurpleAccent.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.purpleAccent, width: 0.8),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.view_in_ar, color: Colors.white, size: 11),
                  SizedBox(width: 4),
                  Text(
                    "UNITY 3D",
                    style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 0.6),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActions(GameStateProvider state, Player me, GameRoom room) {
    if (me.isHunter && state.targetedPlayerForAction != null) {
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: const Icon(Icons.flash_on, size: 26),
          label: Text(
            "TAG ${(state.nearestTargetName ?? 'RUNNER').toUpperCase()}!",
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
          ),
          onPressed: () => state.executeTag(),
        ),
      );
    }

    if (me.isShadow && me.isAlive && state.canLootAirdrop) {
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.amberAccent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: const Icon(Icons.inventory_2, size: 24),
          label: const Text("LOOT AIRDROP (+100 HP, HUNTER GUN)", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
          onPressed: () => state.lootAirdrop(),
        ),
      );
    }

    if (me.isShadow &&
        me.isAlive &&
        state.hasHunterGun &&
        state.nearestHunterDistance != null &&
        state.nearestHunterDistance! <= 25.0) {
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: const Icon(Icons.gps_fixed, size: 24),
          label: Text(
            "FIRE HUNTER GUN (-50 HP · ${state.hunterGunTimeFormatted})",
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
          ),
          onPressed: () => state.fireHunterGun(),
        ),
      );
    }

    if (me.isShadow && me.isAlive && state.hasFlareGun) {
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.deepOrangeAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: const Icon(Icons.fireplace, size: 24),
          label: Text("FIRE FLARE GUN (${state.myFlareGunCount})", style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
          onPressed: () => state.fireFlareGun(),
        ),
      );
    }

    if (me.isHunter && state.nearestTargetDistance != null && state.nearestTargetDistance! <= 25.0) {
      return Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF111827).withOpacity(0.92),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.orangeAccent),
        ),
        child: Text(
          "RADAR: ${(state.nearestTargetName ?? 'RUNNER').toUpperCase()} • ${state.nearestTargetDistance!.toStringAsFixed(1)}m",
          style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 12),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  bool _shouldShowChatButton(Player me, GameStateProvider state) {
    if (me.isSpectator) return false;
    if (me.isHunter && state.hunterCount > 1) return true;
    if (me.isShadow && state.shadowCount > 1) return true;
    return false;
  }

  void _showExpandedMapDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => Consumer<GameStateProvider>(
        builder: (context, liveState, _) {
          final room = liveState.room;
          if (room == null) return const SizedBox.shrink();
          return Dialog(
            backgroundColor: const Color(0xFF0F172A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: Colors.cyanAccent, width: 1.5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.map, color: Colors.cyanAccent, size: 18),
                          SizedBox(width: 6),
                          Text(
                            "ARENA TACTICAL MAP",
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                        ],
                      ),
                      Text(
                        "ZONE ${room.currentRadius.toInt()}m",
                        style: TextStyle(
                          color: room.isShrinking ? Colors.redAccent : Colors.cyanAccent,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: 280,
                    height: 280,
                    decoration: BoxDecoration(
                      color: const Color(0xFF070B12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: CustomPaint(
                        size: const Size(280, 280),
                        painter: _VirtualArenaMapPainter(
                          state: liveState,
                          toMeters: _toMeters,
                          bearingDegrees: _compassBearingDeg,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      _MapLegendDot(color: Colors.white, label: "You"),
                      _MapLegendDot(color: Colors.cyanAccent, label: "Runners"),
                      _MapLegendDot(color: Colors.redAccent, label: "Taggers"),
                      _MapLegendDot(color: Colors.greenAccent, label: "Supplies"),
                      _MapLegendDot(color: Colors.amberAccent, label: "Airdrop"),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text("CLOSE", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildGameOverBanner(
    BuildContext context,
    GameRoom room,
    Player me,
    GameStateProvider state,
  ) {
    final didHunterWin = room.winningTeam == 'HUNTER';
    final didIWin = me.isSpectator ? true : ((me.isHunter && didHunterWin) || (me.isShadow && !didHunterWin));
    final title = me.isSpectator ? "MATCH FINISHED" : (didIWin ? "VICTORY!" : "DEFEAT!");
    final color = me.isSpectator ? Colors.amberAccent : (didIWin ? Colors.amberAccent : Colors.redAccent);

    return Container(
      color: Colors.black87,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF111827),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: color.withOpacity(0.6), width: 2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(didIWin ? Icons.emoji_events : Icons.sentiment_dissatisfied, color: color, size: 64),
            const SizedBox(height: 12),
            Text(title, style: TextStyle(color: color, fontSize: 28, fontWeight: FontWeight.w900)),
            const SizedBox(height: 16),
            Text(
              "Duration: ${state.matchDurationFormatted} · Tags: ${state.tagsLanded} · Heals: ${state.supplementsUsed}",
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.cyanAccent, foregroundColor: Colors.black),
              icon: const Icon(Icons.replay),
              onPressed: () {
                context.read<GameStateProvider>().leaveRoom();
                Navigator.of(context).popUntil((route) => route.isFirst);
              },
              label: const Text("PLAY AGAIN / LOBBY", style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapLegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _MapLegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _VirtualArenaMapPainter extends CustomPainter {
  final GameStateProvider state;
  final (double, double) Function(double, double, double, double) toMeters;
  final double bearingDegrees;

  _VirtualArenaMapPainter({
    required this.state,
    required this.toMeters,
    required this.bearingDegrees,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final room = state.room;
    final me = state.me;
    if (room == null || me == null) return;

    final maxSpan = max(room.zoneConfig.initialRadiusMeters * 1.15, 100.0);
    final half = size.width / 2;
    final scale = half / maxSpan;

    Offset worldToCanvas(double x, double z) {
      return Offset(half + x * scale, half + z * scale);
    }

    // Realistic Terrain Base & Elevation Contours
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = const Color(0xFF274223),
    );

    // Subtle Hill Terrain Contours
    final hillPaint = Paint()..color = const Color(0xFF36592E).withOpacity(0.55);
    final ridgePaint = Paint()..color = const Color(0xFF5D5343).withOpacity(0.4);
    for (int gx = -4; gx <= 4; gx++) {
      for (int gz = -4; gz <= 4; gz++) {
        final wx = gx * 110.0;
        final wz = gz * 110.0;
        final h = sin(wx * 0.011) * cos(wz * 0.011);
        final pt = worldToCanvas(wx, wz);
        if (h > 0.25) {
          canvas.drawCircle(pt, 42 * scale, ridgePaint);
        } else if (h < -0.15) {
          canvas.drawCircle(pt, 48 * scale, hillPaint);
        }
      }
    }

    // Proper Paved Cross Roads & Outer Ring Road (180m)
    final asphaltPaint = Paint()
      ..color = const Color(0xFF333945)
      ..strokeWidth = max(3.5, 16.0 * scale)
      ..style = PaintingStyle.stroke;
    final centerLinePaint = Paint()
      ..color = const Color(0xFFFACC15).withOpacity(0.8)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;

    // Cross Roads
    canvas.drawLine(Offset(half, 0), Offset(half, size.height), asphaltPaint);
    canvas.drawLine(Offset(0, half), Offset(size.width, half), asphaltPaint);
    canvas.drawLine(Offset(half, 0), Offset(half, size.height), centerLinePaint);
    canvas.drawLine(Offset(0, half), Offset(size.width, half), centerLinePaint);

    // Outer Ring Road
    final ringRadiusPx = 180.0 * scale;
    canvas.drawCircle(Offset(half, half), ringRadiusPx, asphaltPaint);
    canvas.drawCircle(Offset(half, half), ringRadiusPx, centerLinePaint);

    // Exact 3D Mountain Peaks on Map
    const peaks = [
      [-120.0, -125.0, 48.0],
      [135.0, -115.0, 44.0],
      [-135.0, 130.0, 50.0],
      [140.0, 135.0, 46.0],
      [0.0, -230.0, 52.0],
      [230.0, 0.0, 42.0],
    ];
    final mtnPaint = Paint()..color = const Color(0xFF6B5E4C).withOpacity(0.55);
    for (final pk in peaks) {
      canvas.drawCircle(worldToCanvas(pk[0], pk[1]), pk[2] * scale * 0.7, mtnPaint);
    }

    // Exact 1:1 Building Footprints matching arena_3d.html (mulberry32 PRNG)
    int seed = 2166136261;
    final roomStr = room.id.isNotEmpty ? room.id : 'ZONE1';
    for (int i = 0; i < roomStr.length; i++) {
      seed ^= roomStr.codeUnitAt(i);
      seed = (seed * 16777619) & 0xFFFFFFFF;
    }
    double nextRand() {
      seed = (seed + 0x6D2B79F5) & 0xFFFFFFFF;
      int t = seed;
      t = (t ^ (t >> 15)) * (t | 1) & 0xFFFFFFFF;
      t = (t ^ (t + ((t ^ (t >> 7)) * (t | 61) & 0xFFFFFFFF))) & 0xFFFFFFFF;
      return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0;
    }

    final bldgPaint = Paint()..color = const Color(0xFF94A3B8);
    final bldgStroke = Paint()
      ..color = Colors.black54
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (int i = 0; i < 16; i++) {
      double bx = (nextRand() - 0.5) * 680;
      double bz = (nextRand() - 0.5) * 680;
      if (bx.abs() < 26) bx += bx >= 0 ? 28 : -28;
      if (bz.abs() < 26) bz += bz >= 0 ? 28 : -28;
      final bpt = worldToCanvas(bx, bz);
      final bw = max(4.0, 16.0 * scale);
      final rect = Rect.fromCenter(center: bpt, width: bw, height: bw);
      canvas.drawRect(rect, bldgPaint);
      canvas.drawRect(rect, bldgStroke);
    }

    // Surrounding Tree Clusters
    final treePaint = Paint()..color = const Color(0xFF1B4D27);
    for (int i = 0; i < 65; i++) {
      final tx = (nextRand() - 0.5) * 820;
      final tz = (nextRand() - 0.5) * 820;
      if (tx.abs() < 12 || tz.abs() < 12) continue;
      canvas.drawCircle(worldToCanvas(tx, tz), max(1.5, 3.2 * scale), treePaint);
    }

    // Safe Zone Circle
    final zoneCenter = Offset(half, half);
    final zoneRadiusPx = room.currentRadius * scale;
    final zoneFill = Paint()
      ..color = (room.isShrinking ? Colors.redAccent : Colors.cyanAccent).withOpacity(0.10)
      ..style = PaintingStyle.fill;
    final zoneStroke = Paint()
      ..color = room.isShrinking ? Colors.redAccent : Colors.cyanAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawCircle(zoneCenter, zoneRadiusPx, zoneFill);
    canvas.drawCircle(zoneCenter, zoneRadiusPx, zoneStroke);

    final cLat = room.centerLat != 0.0 ? room.centerLat : GameStateProvider.virtualOriginLat;
    final cLng = room.centerLng != 0.0 ? room.centerLng : GameStateProvider.virtualOriginLng;

    // Pickups
    for (final item in state.pickups) {
      if (item.isCollected && item.type != PickupType.healthDrink) continue;
      if (item.type == PickupType.flareGun && me.isHunter) continue;
      final (px, pz) = toMeters(item.lat, item.lng, cLat, cLng);
      final pt = worldToCanvas(px, pz);
      final pPaint = Paint()
        ..color = item.isCollected
            ? Colors.grey.shade600
            : (item.type == PickupType.healthDrink
                ? Colors.greenAccent
                : (item.type == PickupType.flareGun ? Colors.deepOrangeAccent : Colors.pinkAccent));
      canvas.drawCircle(pt, item.isCollected ? 2.0 : 2.8, pPaint);
    }

    // Airdrop crate & plane
    if (state.activeAirdrop != null) {
      final ad = state.activeAirdrop!;
      final (ax, az) = toMeters(ad.dropLat, ad.dropLng, cLat, cLng);
      final apt = worldToCanvas(ax, az);
      canvas.drawRect(
        Rect.fromCenter(center: apt, width: 6, height: 6),
        Paint()..color = ad.isLooted ? Colors.grey : Colors.amberAccent,
      );
      if (ad.isPlaneFlying) {
        final (plx, plz) = toMeters(ad.currentPlaneLat, ad.currentPlaneLng, cLat, cLng);
        canvas.drawCircle(worldToCanvas(plx, plz), 3.5, Paint()..color = Colors.cyanAccent);
      }
    }

    // Other Players (same team always visible, cross-team within 5m)
    for (final other in state.otherPlayers.values) {
      if (!state.isPlayerVisibleOnMap(other)) continue;
      final (ox, oz) = toMeters(other.lat, other.lng, cLat, cLng);
      final opt = worldToCanvas(ox, oz);
      final pColor = other.isHunter ? Colors.redAccent : Colors.cyanAccent;
      canvas.drawCircle(opt, 4.2, Paint()..color = pColor);
      canvas.drawCircle(
        opt,
        4.2,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    // Self Marker + Directional View Cone
    final (mx, mz) = toMeters(me.lat, me.lng, cLat, cLng);
    final mpt = worldToCanvas(mx, mz);
    final myColor = me.isHunter ? Colors.redAccent : (me.isSpectator ? Colors.amberAccent : Colors.white);

    // Draw player facing FOV cone (bearingDegrees: 0=North/-Y, 90=East/+X)
    final dirAngle = (bearingDegrees - 90.0) * pi / 180.0;
    final conePath = Path()
      ..moveTo(mpt.dx, mpt.dy)
      ..arcTo(
        Rect.fromCircle(center: mpt, radius: 18),
        dirAngle - 0.42,
        0.84,
        false,
      )
      ..close();
    canvas.drawPath(
      conePath,
      Paint()..color = Colors.cyanAccent.withOpacity(0.28),
    );

    canvas.drawCircle(mpt, 5.0, Paint()..color = myColor);
    canvas.drawCircle(
      mpt,
      7.0,
      Paint()
        ..color = myColor.withOpacity(0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Map Compass Cardinal Letters (N, E, S, W)
    void drawCardinal(String text, Offset pos, Color c) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: c, fontSize: 9, fontWeight: FontWeight.w900),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }

    drawCardinal('N', Offset(half, 8), Colors.redAccent);
    drawCardinal('S', Offset(half, size.height - 8), Colors.white70);
    drawCardinal('W', Offset(8, half), Colors.white70);
    drawCardinal('E', Offset(size.width - 8, half), Colors.white70);
  }

  @override
  bool shouldRepaint(covariant _VirtualArenaMapPainter oldDelegate) => true;
}

/// Top Battle-Royale Compass Bar with scrolling cardinal ticks & degree readout
class _CompassBar extends StatelessWidget {
  final double bearingDegrees;
  const _CompassBar({required this.bearingDegrees});

  String _cardinalLabel(double deg) {
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    return dirs[((deg + 22.5) ~/ 45) % 8];
  }

  @override
  Widget build(BuildContext context) {
    final rounded = bearingDegrees.round() % 360;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withOpacity(0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.cyanAccent.withOpacity(0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 190,
            height: 20,
            child: CustomPaint(
              painter: _CompassRibbonPainter(bearingDegrees: bearingDegrees),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.cyanAccent.withOpacity(0.18),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              "${rounded.toString().padLeft(3, '0')}° ${_cardinalLabel(bearingDegrees)}",
              style: const TextStyle(
                color: Colors.cyanAccent,
                fontWeight: FontWeight.w900,
                fontSize: 10,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompassRibbonPainter extends CustomPainter {
  final double bearingDegrees;
  _CompassRibbonPainter({required this.bearingDegrees});

  static const Map<int, String> _labels = {
    0: 'N',
    45: 'NE',
    90: 'E',
    135: 'SE',
    180: 'S',
    225: 'SW',
    270: 'W',
    315: 'NW',
  };

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const pxPerDeg = 2.2;

    // Center indicator triangle
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, 5),
      Paint()
        ..color = Colors.amberAccent
        ..strokeWidth = 2.0,
    );

    for (int deg = -180; deg <= 540; deg += 15) {
      double diff = deg - bearingDegrees;
      while (diff > 180) diff -= 360;
      while (diff < -180) diff += 360;
      final x = cx + diff * pxPerDeg;
      if (x < 4 || x > size.width - 4) continue;

      final norm = ((deg % 360) + 360) % 360;
      final label = _labels[norm];
      if (label != null) {
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              color: label == 'N' ? Colors.redAccent : Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w900,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, 6));
      } else {
        canvas.drawLine(
          Offset(x, 8),
          Offset(x, 14),
          Paint()
            ..color = Colors.white38
            ..strokeWidth = 1.0,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CompassRibbonPainter oldDelegate) =>
      (oldDelegate.bearingDegrees - bearingDegrees).abs() > 0.2;
}
