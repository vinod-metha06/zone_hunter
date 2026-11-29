import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';
import '../models/player.dart';
import '../models/game_room.dart';
import '../models/pickup.dart';
import '../models/airdrop.dart';
import '../providers/game_state_provider.dart';
import '../config/map_config.dart';
import 'widgets/storm_overlay.dart';
import 'widgets/team_chat_drawer.dart';
import 'widgets/backup_pack_widget.dart';
import 'widgets/pulsing_effect.dart';
import 'virtual_3d_game_screen.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  final MapController _mapController = MapController();

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<GameStateProvider>();
    final me = state.me;
    final room = state.room;

    if (me == null || room == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (state.isVirtualMode) {
      return const Virtual3dGameScreen();
    }

    final myPosition = ll.LatLng(me.lat, me.lng);
    final centerPosition = ll.LatLng(room.centerLat, room.centerLng);
    final effectiveCenter = myPosition.latitude != 0.0
        ? myPosition
        : (centerPosition.latitude != 0.0 ? centerPosition : const ll.LatLng(37.7749, -122.4194));

    return Scaffold(
      backgroundColor: const Color(0xFF0A0E14),
      body: Stack(
        children: [
          // 1. Tactical Live Map
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: effectiveCenter,
              initialZoom: 16.5,
              maxZoom: 21.5,
              minZoom: 3.0,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              // Tactical map tiles (Satellite aerial view / Tactical dark / Carto)
              ValueListenableBuilder<MapStyle>(
                valueListenable: MapConfig.activeStyleNotifier,
                builder: (context, style, _) => MapConfig.buildTacticalTileLayer(style),
              ),

              // Safe Zone Circle (Animated Shrinking)
              if (room.centerLat != 0.0)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: centerPosition,
                      radius: room.currentRadius,
                      useRadiusInMeter: true,
                      color: Colors.cyanAccent.withOpacity(0.08),
                      borderColor: room.isShrinking ? Colors.redAccent : Colors.cyanAccent,
                      borderStrokeWidth: 3.5,
                    ),
                  ],
                ),

              // Pickups (Energy Drinks / Extra Lives / Flare Guns)
              MarkerLayer(
                markers: state.pickups
                    .where((p) {
                      // Health supplements stay visible as LOOTED so players know they're gone
                      if (p.isCollected && p.type != PickupType.healthDrink) return false;
                      // Flare Gun is visible strictly to Shadows and Spectators only!
                      if (p.type == PickupType.flareGun && me.isHunter) return false;
                      return true;
                    })
                    .map((item) => Marker(
                          point: ll.LatLng(item.lat, item.lng),
                          width: item.isCollected
                              ? 52
                              : (item.type == PickupType.flareGun ? 36 : 32),
                          height: item.isCollected
                              ? 42
                              : (item.type == PickupType.flareGun ? 36 : 32),
                          child: _buildPickupMarker(item),
                        ))
                    .toList(),
              ),

              // Other Players (Same team always visible; Hunter<->Shadow only within 5m)
              MarkerLayer(
                markers: state.otherPlayers.values
                    .where((player) => state.isPlayerVisibleOnMap(player))
                    .map((player) {
                      return Marker(
                        point: ll.LatLng(player.lat, player.lng),
                        width: player.isDowned ? 54 : 38,
                        height: player.isDowned ? 54 : 38,
                        child: _buildPlayerMarker(player),
                      );
                    })
                    .toList(),
              ),

              // Hunter 3-Second Knockout Ping (Flashing on Hunters' and Spectators' maps!)
              if ((me.isHunter || me.isSpectator) && state.activeKnockoutPing != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: ll.LatLng(
                        state.activeKnockoutPing!.lat,
                        state.activeKnockoutPing!.lng,
                      ),
                      width: 90,
                      height: 90,
                      child: _buildKnockoutSonarPing(state.activeKnockoutPing!.shadowName),
                    ),
                  ],
                ),

              // Self Marker (with live radar pulse animation)
              MarkerLayer(
                markers: [
                  Marker(
                    point: myPosition,
                    width: 60,
                    height: 60,
                    child: PulsingRipple(
                      color: me.isHunter
                          ? Colors.redAccent
                          : (me.isSpectator ? Colors.amberAccent : Colors.cyanAccent),
                      child: _buildSelfMarker(me),
                    ),
                  ),
                ],
              ),

              // Supply Plane Flight Path, Travelled Trail & Airdrop Crate
              if (state.activeAirdrop != null && _isAirdropVisibleToMe(me, state.activeAirdrop!)) ...[
                if (state.activeAirdrop!.isPlaneFlying)
                  StreamBuilder<int>(
                    stream: Stream.periodic(const Duration(milliseconds: 60), (i) => i),
                    builder: (context, _) {
                      final airdrop = state.activeAirdrop!;
                      final startPt = ll.LatLng(airdrop.planeStartLat, airdrop.planeStartLng);
                      final endPt = ll.LatLng(airdrop.planeEndLat, airdrop.planeEndLng);
                      final currentPt = ll.LatLng(airdrop.currentPlaneLat, airdrop.currentPlaneLng);
                      return Stack(
                        children: [
                          PolylineLayer(
                            polylines: [
                              // Full planned flight path (subtle dashed guide)
                              Polyline(
                                points: [startPt, endPt],
                                strokeWidth: 2.0,
                                color: Colors.cyanAccent.withOpacity(0.25),
                                pattern: StrokePattern.dashed(segments: const [8, 6]),
                              ),
                              // Path already travelled by the plane (bright contrail)
                              Polyline(
                                points: [startPt, currentPt],
                                strokeWidth: 3.5,
                                color: Colors.cyanAccent.withOpacity(0.9),
                              ),
                            ],
                          ),
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: currentPt,
                                width: 54,
                                height: 54,
                                child: _buildFlyingPlaneMarker(airdrop.planeHeadingRadians),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                MarkerLayer(
                  markers: [
                    // Airdrop Drop Location (Parachute & Crate)
                    Marker(
                      point: ll.LatLng(
                        state.activeAirdrop!.dropLat,
                        state.activeAirdrop!.dropLng,
                      ),
                      width: 84,
                      height: 84,
                      child: _buildAirdropCrateMarker(me, state.activeAirdrop!),
                    ),
                  ],
                ),
              ],
            ],
          ),

          // 2. Storm Damage Flashing Overlay (Spectators immune)
          StormOverlay(isOutside: me.isSpectator ? false : state.isOutsideZone),

          // 2.2 Urgent Shadow Danger Alert when inside Hunter's tagging radius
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
                            boxShadow: [
                              BoxShadow(color: Colors.redAccent.withOpacity(0.6), blurRadius: 16),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.warning_rounded, color: Colors.white, size: 22),
                              const SizedBox(width: 8),
                              Text(
                                "HUNTER IN TAG RANGE (${state.nearestHunterDistance?.toStringAsFixed(1) ?? '<5'}m)! RUN!",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  letterSpacing: 0.8,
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
            ),

          // 2.3 Hunter Alert Banner when a Shadow claims the Airdrop Hunter Gun
          if (me.isHunter && state.showHunterGunAlert)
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
                            border: Border.all(color: Colors.orangeAccent, width: 2),
                            boxShadow: [
                              BoxShadow(color: Colors.orangeAccent.withOpacity(0.5), blurRadius: 16),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.gps_fixed, color: Colors.orangeAccent, size: 22),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  "${(state.hunterGunAlertShadowName ?? 'A Shadow').toUpperCase()} HAS THE HUNTER GUN! (-50 HP · 2m)",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                    letterSpacing: 0.6,
                                  ),
                                  textAlign: TextAlign.center,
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
            ),

          // 2.5 Auto-Dismissible Red Splash Alert for Shadows when Hunter Ghosts
          if (state.showGhostSplash && !me.isSpectator)
            _buildGhostAlertSplash(state.ghostAlertHunterName),

          // 2.55 Auto-Dismissible Flare Gun Alert for ALL players (Hunters & Shadows)
          if (state.showFlareAlertSplash)
            _buildFlareAlertSplash(state.flareAlertCallerName, me.isHunter),

          // 2.6 Live Kill / Revive Event Feed (Last 3 events)
          if (state.feedEvents.isNotEmpty)
            _buildKillFeed(state.feedEvents.take(3).toList()),

          // 3. Top Status HUD
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: _buildTopHud(context, state, me, room),
            ),
          ),

          // 4. Bottom Contextual Action Bar (Tag / Revive / Start)
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                child: KeyedSubtree(
                  key: ValueKey('${state.targetedPlayerForAction ?? "none"}_${me.role.name}_${state.canLootAirdrop}_${state.hasFlareGun}'),
                  child: _buildBottomActions(context, state, me, room),
                ),
              ),
            ),
          ),

          // 4.4 Floating Animated Backup Pack (For alive Shadows)
          if (me.isShadow && me.isAlive)
            Positioned(
              left: 16,
              bottom: 105,
              child: BackupPackWidget(state: state),
            ),

          // 4.5 Floating Tactical Team Radio Chat Trigger
          if (_shouldShowChatButton(me, state))
            Positioned(
              right: 16,
              bottom: 105,
              child: _buildChatFloatingButton(context, state, me),
            ),

          // 4.6 Floating Map Style Toggle (Satellite / Dark Vector / Carto)
          Positioned(
            right: 16,
            bottom: _shouldShowChatButton(me, state) ? 165 : 105,
            child: _buildMapStyleToggle(),
          ),

          // 4.7 Floating "My Location" Re-center Button
          Positioned(
            right: 16,
            bottom: _shouldShowChatButton(me, state) ? 215 : 155,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  if (myPosition.latitude != 0.0 || myPosition.longitude != 0.0) {
                    _mapController.move(myPosition, 17.5);
                  } else if (centerPosition.latitude != 0.0) {
                    _mapController.move(centerPosition, 16.5);
                  }
                },
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111827).withOpacity(0.9),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.cyanAccent, width: 1.5),
                    boxShadow: [
                      BoxShadow(color: Colors.cyanAccent.withOpacity(0.3), blurRadius: 8),
                    ],
                  ),
                  child: const Icon(Icons.my_location, color: Colors.cyanAccent, size: 20),
                ),
              ),
            ),
          ),

          // 5. Game Over Win/Loss Banner
          if (room.status == GameStatus.finished)
            _buildGameOverBanner(context, room, me, state),
        ],
      ),
    );
  }

  Widget _buildMapStyleToggle() {
    return ValueListenableBuilder<MapStyle>(
      valueListenable: MapConfig.activeStyleNotifier,
      builder: (context, style, _) {
        final isSatellite = style == MapStyle.satellite;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => MapConfig.cycleStyle(),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF111827).withOpacity(0.88),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSatellite ? Colors.greenAccent : Colors.cyanAccent,
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (isSatellite ? Colors.greenAccent : Colors.cyanAccent).withOpacity(0.35),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    MapConfig.styleIcon,
                    color: isSatellite ? Colors.greenAccent : Colors.cyanAccent,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    MapConfig.styleDisplayName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopHud(BuildContext context, GameStateProvider state, Player me, GameRoom room) {
    IconData roleIcon;
    Color roleColor;
    String roleLabel;

    if (me.isHunter) {
      roleIcon = Icons.track_changes;
      roleColor = Colors.redAccent;
      roleLabel = me.nickname.toUpperCase();
    } else if (me.isSpectator) {
      roleIcon = Icons.remove_red_eye;
      roleColor = Colors.amberAccent;
      roleLabel = "${me.nickname.toUpperCase()} (OBSERVER)";
    } else {
      roleIcon = Icons.visibility_off;
      roleColor = Colors.cyanAccent;
      roleLabel = me.nickname.toUpperCase();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Role & Nickname + Bluetooth Sentinel Indicator
              Row(
                children: [
                  Icon(roleIcon, color: roleColor, size: 20),
                  const SizedBox(width: 6),
                  Text(
                    roleLabel,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _showBluetoothInfoSheet(context, state),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.greenAccent.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.greenAccent.withOpacity(0.4)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bluetooth, color: Colors.greenAccent, size: 12),
                          SizedBox(width: 3),
                          Text(
                            "BLE ON",
                            style: TextStyle(
                              color: Colors.greenAccent,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              // Zone Phase & Safe Zone Countdown Badge
              Builder(
                builder: (_) {
                  final remainingSecs = room.zoneSecondsRemaining;
                  final isUrgent = !room.isShrinking &&
                      !room.isFinalZone &&
                      remainingSecs > 0 &&
                      remainingSecs <= 20;
                  final Color badgeColor = (room.isFinalZone || isUrgent)
                      ? Colors.redAccent
                      : (room.isShrinking ? Colors.orangeAccent : Colors.cyanAccent);
                  final String zoneText = room.isFinalZone
                      ? "FINAL ZONE"
                      : room.isShrinking
                          ? "SHRINKING · ${room.zoneTimeRemainingFormatted}"
                          : isUrgent
                              ? "ZONE ${room.currentPhase}/${room.zoneConfig.totalZones} · ${remainingSecs}s!"
                              : "ZONE ${room.currentPhase}/${room.zoneConfig.totalZones} · ${room.zoneTimeRemainingFormatted}";

                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: badgeColor.withOpacity(isUrgent ? 0.35 : 0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: badgeColor,
                        width: isUrgent ? 1.8 : 1.0,
                      ),
                      boxShadow: isUrgent
                          ? [
                              BoxShadow(
                                color: Colors.redAccent.withOpacity(0.55),
                                blurRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isUrgent || room.isShrinking) ...[
                          Icon(
                            isUrgent ? Icons.warning_amber_rounded : Icons.timer,
                            color: badgeColor,
                            size: 13,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          zoneText,
                          style: TextStyle(
                            color: isUrgent ? Colors.white : badgeColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Spectator Overseer Scoreboard View
          if (me.isSpectator) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildSpectatorStat("SHADOWS", "${state.aliveShadowsCount} Alive", Colors.cyanAccent),
                _buildSpectatorStat("HUNTERS", "${state.hunterCount} Active", Colors.redAccent),
                _buildSpectatorStat(
                  "SAFE ZONE",
                  room.isShrinking ? "Shrinking!" : "${room.currentRadius.toInt()}m",
                  Colors.amberAccent,
                ),
              ],
            ),
          ] else if (me.isShadow) ...[
            // Shadow HP Bar & 200s Storm Tolerance
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.0, end: me.hp / 100.0),
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutCubic,
                      builder: (context, animatedHp, _) => LinearProgressIndicator(
                        value: animatedHp,
                        minHeight: 12,
                        backgroundColor: Colors.white10,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          me.hp > 50 ? Colors.greenAccent : (me.hp > 20 ? Colors.orangeAccent : Colors.redAccent),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text("${me.hp} HP", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            // Storm Status for Shadow
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      state.isOutsideZone ? Icons.warning_amber_rounded : Icons.shield_outlined,
                      color: state.isOutsideZone ? Colors.redAccent : Colors.greenAccent,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      state.isOutsideZone ? "STORM: -1 HP / 2s" : "Storm Tol: 200s",
                      style: TextStyle(
                        color: state.isOutsideZone ? Colors.redAccent : Colors.white60,
                        fontSize: 11,
                        fontWeight: state.isOutsideZone ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.favorite, color: Colors.pinkAccent, size: 14),
                    const SizedBox(width: 4),
                    Text(
                      room.isFinalZone ? "Lives: LOCKED" : "Lives: ${me.extraLives}",
                      style: TextStyle(
                        color: room.isFinalZone ? Colors.redAccent : Colors.white60,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      state.isHunterVisibleOnMap ? Icons.radar : Icons.visibility_off,
                      color: state.isHunterVisibleOnMap ? Colors.cyanAccent : Colors.orangeAccent,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      state.isHunterVisibleOnMap ? "Hunter: MAP" : "Hunter: HIDDEN",
                      style: TextStyle(
                        color: state.isHunterVisibleOnMap ? Colors.cyanAccent : Colors.orangeAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ] else ...[
            // Hunter View: HP Bar (100s Storm Tolerance) + Shadows Remaining
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: me.hp / 100.0,
                      minHeight: 12,
                      backgroundColor: Colors.white10,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        me.hp > 50 ? Colors.redAccent : Colors.orangeAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text("${me.hp} HP", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      state.isOutsideZone ? Icons.warning_amber_rounded : Icons.shield_outlined,
                      color: state.isOutsideZone ? Colors.redAccent : Colors.orangeAccent,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      state.isOutsideZone ? "STORM: -1 HP / 1s!" : "Storm Tol: 100s",
                      style: TextStyle(
                        color: state.isOutsideZone ? Colors.redAccent : Colors.white60,
                        fontSize: 11,
                        fontWeight: state.isOutsideZone ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
                Text(
                  "Shadows Left: ${state.aliveShadowsCount}",
                  style: const TextStyle(color: Colors.cyanAccent, fontSize: 12, fontWeight: FontWeight.w700),
                ),
                Text(
                  room.isShrinking ? "SHRINKING!" : "RADIUS: ${room.currentRadius.toInt()}m",
                  style: TextStyle(
                    color: room.isShrinking ? Colors.redAccent : Colors.white60,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            if (me.isHunter && me.isGhosted) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.purple.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.purpleAccent),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.blur_on, color: Colors.purpleAccent, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      "GHOST CLOAK: ${me.ghostSecondsRemaining}s",
                      style: const TextStyle(
                        color: Colors.purpleAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSpectatorStat(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _buildBottomActions(BuildContext context, GameStateProvider state, Player me, GameRoom room) {
    // Spectators have no physical actions (God-view only)
    if (me.isSpectator) return const SizedBox.shrink();

    // 1. Host Start Match Button (Before game begins)
    if (state.isHost && room.status == GameStatus.lobby) {
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: state.canStartMatch ? Colors.cyanAccent : const Color(0xFF263238),
            foregroundColor: state.canStartMatch ? Colors.black : Colors.white38,
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: Icon(
            state.canStartMatch ? Icons.play_arrow : Icons.lock_outline,
            size: 28,
            color: state.canStartMatch ? Colors.black : Colors.white38,
          ),
          label: Text(
            state.canStartMatch ? "START BATTLE ROYALE" : "MIN 2 PLAYERS (1 HUNTER & 1 SHADOW)",
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: state.canStartMatch ? 16 : 12, letterSpacing: 1.2),
          ),
          onPressed: () {
            if (!state.canStartMatch) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: Colors.red.shade900,
                  content: Text("Cannot start: ${state.cannotStartReason ?? 'Need at least 1 Hunter and 1 Shadow!'}"),
                ),
              );
              return;
            }
            state.startMatch();
          },
        ),
      );
    }

    // 2. Hunter Tag Action (When Runner is within tag range!)
    if (me.isHunter && state.targetedPlayerForAction != null) {
      final targetName = (state.nearestTargetName ?? 'RUNNER').toUpperCase();
      final distText = state.nearestTargetDistance != null
          ? '${state.nearestTargetDistance!.toStringAsFixed(1)}m'
          : 'IN RANGE';
      final lockSource = state.isBleTagDetected ? 'BLE LOCK' : 'IN RANGE';
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 12,
          ),
          icon: Icon(state.isBleTagDetected ? Icons.bluetooth_searching : Icons.flash_on, size: 30),
          label: Text(
            "TAG $targetName ($distText • $lockSource!)",
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 1.5),
          ),
          onPressed: () => state.executeTag(),
        ),
      );
    }

    // 2.5 Hunter Proximity Radar Pill (when Runner is within 25m)
    if (me.isHunter && state.nearestTargetDistance != null && state.nearestTargetDistance! <= 25.0) {
      final targetName = (state.nearestTargetName ?? 'RUNNER').toUpperCase();
      final distText = state.nearestTargetDistance!.toStringAsFixed(1);
      return Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF111827).withOpacity(0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.orangeAccent, width: 1.5),
          boxShadow: [
            BoxShadow(color: Colors.orangeAccent.withOpacity(0.3), blurRadius: 10),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.radar, color: Colors.orangeAccent, size: 22),
            const SizedBox(width: 10),
            Text(
              "RADAR: $targetName • ${distText}m AWAY",
              style: const TextStyle(
                color: Colors.orangeAccent,
                fontWeight: FontWeight.bold,
                fontSize: 13,
                letterSpacing: 1.0,
              ),
            ),
          ],
        ),
      );
    }

    // 3. Shadow Revive Action (Hold for 5s within 1m of downed ally)
    if (me.isShadow && me.isAlive && state.targetedPlayerForAction != null) {
      return Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.greenAccent),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              "DOWNED ALLY IN 1M RANGE",
              style: TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: state.reviveProgress,
              minHeight: 8,
              backgroundColor: Colors.white12,
              valueColor: const AlwaysStoppedAnimation(Colors.greenAccent),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTapDown: (_) => state.startReviveChannel(),
              onTapUp: (_) => state.cancelReviveChannel(),
              onTapCancel: () => state.cancelReviveChannel(),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.greenAccent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(
                  child: Text(
                    "HOLD TO REVIVE (5 SECONDS)",
                    style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 3.8 Loot Airdrop Action (When within 5m of landed supply crate!)
    if (state.canLootAirdrop && me.isAlive) {
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.amberAccent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 12,
          ),
          icon: const Icon(Icons.inventory_2, size: 28),
          label: const Text(
            "LOOT AIRDROP (+100 HP, SHIELD, HUNTER GUN)",
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1.0),
          ),
          onPressed: () => state.lootAirdrop(),
        ),
      );
    }

    // 3.85 Fire Airdrop Hunter Gun (Reduces Hunter HP by 50 within 25m)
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
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 12,
          ),
          icon: const Icon(Icons.gps_fixed, size: 28),
          label: Text(
            "FIRE HUNTER GUN (-50 HP · ${state.nearestHunterDistance!.toStringAsFixed(1)}m · ${state.hunterGunTimeFormatted})",
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 0.8),
          ),
          onPressed: () => state.fireHunterGun(),
        ),
      );
    }

    // 3.9 Fire Flare Gun Action (When Shadow is carrying a Flare Gun)
    if (me.isShadow && me.isAlive && state.hasFlareGun) {
      return Container(
        margin: const EdgeInsets.all(16),
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.deepOrangeAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 12,
          ),
          icon: const Icon(Icons.fireplace, size: 28),
          label: Text(
            "FIRE FLARE GUN (CALL AIRDROP PLANE · ${state.myFlareGunCount})",
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 1.2),
          ),
          onPressed: () => state.fireFlareGun(),
        ),
      );
    }

    // 4. Downed Player Notice (For self when downed - 80s countdown)
    if (me.isDowned) {
      final remaining = me.bleedOutSecondsRemaining;
      final mins = (remaining ~/ 60).toString().padLeft(2, '0');
      final secs = (remaining % 60).toString().padLeft(2, '0');

      return Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.red.shade900.withOpacity(0.95),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.redAccent, width: 2),
          boxShadow: [
            BoxShadow(color: Colors.red.withOpacity(0.5), blurRadius: 16),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.emergency, color: Colors.white, size: 24),
                SizedBox(width: 8),
                Text(
                  "YOU ARE DOWNED!",
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              "Bleed-out in: $mins:$secs · Waiting for a teammate to revive you!",
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    // 5. Eliminated / Disqualified Player Action Panel
    if (me.isEliminated) {
      final isBtDisqualified = state.myEliminationReason == 'BLUETOOTH_DISABLED';
      return Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1015).withOpacity(0.96),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.redAccent, width: 2),
          boxShadow: [
            BoxShadow(color: Colors.redAccent.withOpacity(0.4), blurRadius: 18),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isBtDisqualified ? Icons.bluetooth_disabled : Icons.dangerous,
                  color: Colors.redAccent,
                  size: 26,
                ),
                const SizedBox(width: 8),
                Text(
                  isBtDisqualified ? "DISQUALIFIED: BLUETOOTH OFF" : "YOU ARE ELIMINATED",
                  style: const TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              isBtDisqualified
                  ? "You were eliminated because your Bluetooth was disabled mid-game. ZoneHunter enforces active Bluetooth to ensure fair 1-meter tagging and prevent cheating."
                  : "You bled out or were tagged without extra lives.",
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.exit_to_app, size: 18),
                    label: const Text("EXIT TO LOBBY", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                    onPressed: () {
                      state.leaveRoom();
                      Navigator.of(context).pop();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amberAccent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.remove_red_eye, size: 18),
                    label: const Text("SPECTATE MATCH", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
                    onPressed: () {
                      state.switchToSpectatorView();
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  void _showBluetoothInfoSheet(BuildContext context, GameStateProvider state) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E2430),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.bluetooth, color: Colors.greenAccent, size: 24),
                SizedBox(width: 10),
                Text(
                  "BLUETOOTH ANTI-CHEAT ACTIVE",
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              "Your Bluetooth adapter is actively verified. ZoneHunter continuously monitors Bluetooth state during the match.",
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.redAccent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.redAccent.withOpacity(0.3)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Rule: Turning off Bluetooth mid-match triggers immediate disqualification and broadcasts elimination to all players.",
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.bluetooth_disabled, size: 20),
              label: const Text(
                "TEST ANTI-CHEAT: SIMULATE BLUETOOTH OFF",
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1),
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                state.simulateBluetoothDisconnection();
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _buildSelfMarker(Player me) {
    Color markerColor;
    IconData markerIcon;

    if (me.isHunter) {
      markerColor = me.isGhosted ? Colors.purpleAccent : Colors.redAccent;
      markerIcon = me.isGhosted ? Icons.blur_on : Icons.my_location;
    } else if (me.isSpectator) {
      markerColor = Colors.amberAccent;
      markerIcon = Icons.remove_red_eye;
    } else {
      markerColor = Colors.cyanAccent;
      markerIcon = Icons.person;
    }

    return Container(
      decoration: BoxDecoration(
        color: markerColor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(
            color: markerColor.withOpacity(0.6),
            blurRadius: 14,
          )
        ],
      ),
      child: Icon(
        markerIcon,
        color: Colors.black,
        size: 22,
      ),
    );
  }

  Widget _buildPlayerMarker(Player player) {
    if (player.isDowned) {
      final remaining = player.bleedOutSecondsRemaining;
      final mins = (remaining ~/ 60).toString().padLeft(2, '0');
      final secs = (remaining % 60).toString().padLeft(2, '0');
      final timeStr = "$mins:$secs";

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: Colors.red.shade900,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.redAccent, width: 1.5),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
            ),
            child: Text(
              timeStr,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: Colors.red.shade900,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.redAccent, width: 2),
              boxShadow: [
                BoxShadow(color: Colors.red.withOpacity(0.6), blurRadius: 10),
              ],
            ),
            child: const Icon(Icons.add, color: Colors.white, size: 20),
          ),
        ],
      );
    }

    if (player.isEliminated) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.black54,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white24, width: 1.5),
        ),
        child: const Icon(Icons.close, color: Colors.white38, size: 18),
      );
    }

    if (player.isSpectator) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.amberAccent.withOpacity(0.85),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(color: Colors.amberAccent.withOpacity(0.5), blurRadius: 6),
          ],
        ),
        child: const Icon(Icons.remove_red_eye, color: Colors.black, size: 16),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: player.isHunter ? Colors.redAccent : Colors.greenAccent,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Icon(
        player.isHunter ? Icons.track_changes : Icons.visibility_off,
        color: Colors.black,
        size: 18,
      ),
    );
  }

  Widget _buildPickupMarker(Pickup item) {
    if (item.isCollected) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.black54,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.grey.shade500, width: 1.5),
            ),
            child: Icon(Icons.local_drink, color: Colors.grey.shade400, size: 13),
          ),
          const SizedBox(height: 1),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Colors.redAccent.withOpacity(0.6), width: 0.8),
            ),
            child: const Text(
              "LOOTED",
              style: TextStyle(
                color: Colors.redAccent,
                fontSize: 7,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      );
    }

    IconData icon;
    Color color;
    switch (item.type) {
      case PickupType.healthDrink:
        icon = Icons.local_drink;
        color = Colors.greenAccent;
        break;
      case PickupType.extraLife:
        icon = Icons.favorite;
        color = Colors.pinkAccent;
        break;
      case PickupType.ghostCloak:
        icon = Icons.blur_on;
        color = Colors.purpleAccent;
        break;
      case PickupType.radarBoost:
        icon = Icons.radar;
        color = Colors.amberAccent;
        break;
      case PickupType.hunterBooster:
        icon = Icons.bolt;
        color = Colors.orangeAccent;
        break;
      case PickupType.flareGun:
        icon = Icons.fireplace;
        color = Colors.deepOrangeAccent;
        break;
    }

    return Container(
      decoration: BoxDecoration(
        color: color.withOpacity(0.2),
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: Icon(icon, color: color, size: 18),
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
      child: AnimatedEntry(
        beginOffset: const Offset(0, 0.2),
        duration: const Duration(milliseconds: 350),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: color.withOpacity(0.6), width: 2),
            boxShadow: [
              BoxShadow(color: color.withOpacity(0.25), blurRadius: 24),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                didIWin ? Icons.emoji_events : Icons.sentiment_dissatisfied,
                color: color,
                size: 68,
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                didHunterWin
                    ? "Taggers eliminated all Runners before the final zone!"
                    : "Runners survived until the Final Zone timeout!",
                style: const TextStyle(color: Colors.white70, fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),

              // Match Summary Stats
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildSpectatorStat("DURATION", state.matchDurationFormatted, Colors.cyanAccent),
                    _buildSpectatorStat("TAGS", "${state.tagsLanded}", Colors.redAccent),
                    _buildSpectatorStat("HEALS", "${state.supplementsUsed}", Colors.greenAccent),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.cyanAccent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.replay, size: 20),
                  onPressed: () {
                    context.read<GameStateProvider>().leaveRoom();
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  label: const Text(
                    "PLAY AGAIN / LOBBY",
                    style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGhostAlertSplash(String? hunterName) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [
                Colors.red.withOpacity(0.55),
                Colors.black.withOpacity(0.92),
              ],
              radius: 1.1,
            ),
          ),
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF231116),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.redAccent, width: 3),
                boxShadow: [
                  BoxShadow(color: Colors.redAccent.withOpacity(0.6), blurRadius: 28),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.blur_on, color: Colors.redAccent, size: 64),
                  const SizedBox(height: 12),
                  const Text(
                    "HUNTER GONE GHOST!",
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                      letterSpacing: 2,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "${hunterName ?? 'A Hunter'} claimed the Ghost Cloak!\nTHEY ARE INVISIBLE ON RADAR FOR 3 MINUTES!",
                    style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4, fontWeight: FontWeight.w600),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.redAccent),
                    ),
                    child: const Text(
                      "RADAR JAMMED · WATCH YOUR SURROUNDINGS!",
                      style: TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKnockoutSonarPing(String shadowName) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.redAccent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
          ),
          child: Text(
            "$shadowName DOWN! (3s)",
            style: const TextStyle(
              color: Colors.black,
              fontSize: 8,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.red.withOpacity(0.35),
            border: Border.all(color: Colors.redAccent, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: Colors.redAccent.withOpacity(0.8),
                blurRadius: 18,
                spreadRadius: 2,
              ),
            ],
          ),
          child: const Center(
            child: Icon(Icons.emergency, color: Colors.white, size: 28),
          ),
        ),
      ],
    );
  }

  Widget _buildKillFeed(List<GameFeedEvent> events) {
    return Positioned.fill(
      child: IgnorePointer(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 130, left: 16, right: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: events.map((ev) {
            return AnimatedEntry(
              key: ValueKey(ev.id),
              child: Container(
                margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF111827).withOpacity(0.9),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: ev.color.withOpacity(0.6), width: 1.2),
                boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6)],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(ev.icon, color: ev.color, size: 14),
                  const SizedBox(width: 6),
                  Text(
                    ev.message,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.95),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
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
    );
  }

  bool _shouldShowChatButton(Player me, GameStateProvider state) {
    if (me.isShadow || me.isSpectator) return true;
    // Hunters only chat if there are 2 or more hunters in the game
    if (me.isHunter && state.hunterCount > 1) return true;
    return false;
  }

  Widget _buildChatFloatingButton(BuildContext context, GameStateProvider state, Player me) {
    final teamColor = me.isHunter
        ? Colors.redAccent
        : (me.isSpectator ? Colors.amberAccent : Colors.cyanAccent);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        FloatingActionButton(
          heroTag: 'team_chat_btn',
          backgroundColor: const Color(0xFF161E2E),
          foregroundColor: teamColor,
          elevation: 8,
          shape: CircleBorder(side: BorderSide(color: teamColor.withOpacity(0.8), width: 2)),
          onPressed: () {
            state.markChatAsRead();
            showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (_) => const TeamChatDrawer(),
            ).then((_) => state.setChatSheetClosed());
          },
          child: const Icon(Icons.chat_bubble_rounded, size: 24),
        ),
        if (state.unreadChatCount > 0)
          Positioned(
            right: -2,
            top: -2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.redAccent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(
                "${state.unreadChatCount}",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
      ],
    );
  }

  bool _isAirdropVisibleToMe(Player me, AirdropEvent airdrop) {
    if (me.isHunter) return airdrop.isVisibleToHunter; // 10 seconds only!
    if (me.isShadow) return airdrop.isVisibleToShadow; // Up to 60 seconds (1 minute)!
    return airdrop.isVisibleToSpectator;
  }

  Widget _buildFlyingPlaneMarker(double headingRadians) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.cyanAccent, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.cyanAccent.withOpacity(0.6),
            blurRadius: 16,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Center(
        child: Transform.rotate(
          angle: headingRadians,
          child: const Icon(
            Icons.airplanemode_active,
            color: Colors.cyanAccent,
            size: 30,
          ),
        ),
      ),
    );
  }

  Widget _buildAirdropCrateMarker(Player me, AirdropEvent airdrop) {
    final timerText = me.isHunter
        ? "AIRDROP (${airdrop.hunterSecondsRemaining}s)"
        : (airdrop.isLooted
            ? "LOOTED"
            : "AIRDROP (${airdrop.shadowSecondsRemaining}s)");
    final color = airdrop.isLooted
        ? Colors.grey
        : (me.isHunter ? Colors.redAccent : Colors.amberAccent);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: color.withOpacity(0.9),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.white, width: 1),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
          ),
          child: Text(
            timerText,
            style: const TextStyle(
              color: Colors.black,
              fontSize: 8,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: color.withOpacity(0.25),
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.6),
                blurRadius: 14,
              ),
            ],
          ),
          child: Center(
            child: Icon(
              airdrop.isLooted ? Icons.inventory : Icons.inventory_2,
              color: color,
              size: 24,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFlareAlertSplash(String? callerName, bool isHunter) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [
                (isHunter ? Colors.red : Colors.deepOrange).withOpacity(0.6),
                Colors.black.withOpacity(0.92),
              ],
              radius: 1.1,
            ),
          ),
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF24150E),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.deepOrangeAccent, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: Colors.deepOrangeAccent.withOpacity(0.6),
                    blurRadius: 28,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.fireplace, color: Colors.deepOrangeAccent, size: 64),
                  const SizedBox(height: 12),
                  const Text(
                    "FLARE GUN TRIGGERED!",
                    style: TextStyle(
                      color: Colors.deepOrangeAccent,
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                      letterSpacing: 2,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isHunter
                        ? "${callerName ?? 'A Shadow'} fired a Flare Gun!\nSUPPLY PLANE INCOMING! Drop coordinates revealed on your radar for 10 SECONDS!"
                        : "${callerName ?? 'A teammate'} fired a Flare Gun!\nSUPPLY PLANE INCOMING! Drop crate visible on your map for 1 MINUTE!",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.deepOrange.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.deepOrangeAccent),
                    ),
                    child: Text(
                      isHunter
                          ? "HUNTER ALERT: DROP VISIBLE FOR 10 SECONDS ONLY!"
                          : "SUPPLY CRATE ACTIVE FOR 1 MINUTE · GO LOOT!",
                      style: const TextStyle(
                        color: Colors.deepOrangeAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
