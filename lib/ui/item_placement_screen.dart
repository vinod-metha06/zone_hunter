import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';
import '../models/pickup.dart';
import '../providers/game_state_provider.dart';
import '../config/map_config.dart';

class ItemPlacementScreen extends StatefulWidget {
  const ItemPlacementScreen({super.key});

  @override
  State<ItemPlacementScreen> createState() => _ItemPlacementScreenState();
}

class _ItemPlacementScreenState extends State<ItemPlacementScreen> {
  final MapController _mapController = MapController();
  PickupType _selectedType = PickupType.healthDrink;
  bool _deleteMode = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recenterToCurrentGps(silent: true);
    });
  }

  Future<void> _recenterToCurrentGps({bool silent = false}) async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 4),
      );
      if (mounted) {
        final state = context.read<GameStateProvider>();
        if (state.me != null) {
          state.me!.lat = pos.latitude;
          state.me!.lng = pos.longitude;
        }
        if (state.room != null) {
          state.room!.centerLat = pos.latitude;
          state.room!.centerLng = pos.longitude;
        }
        _mapController.move(ll.LatLng(pos.latitude, pos.longitude), 16.5);
        if (!silent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Centered to your live GPS location!"),
              backgroundColor: Colors.cyanAccent,
              duration: Duration(seconds: 2),
            ),
          );
        }
        setState(() {});
      }
    } catch (_) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null && mounted) {
          final state = context.read<GameStateProvider>();
          if (state.me != null) {
            state.me!.lat = last.latitude;
            state.me!.lng = last.longitude;
          }
          if (state.room != null) {
            state.room!.centerLat = last.latitude;
            state.room!.centerLng = last.longitude;
          }
          _mapController.move(ll.LatLng(last.latitude, last.longitude), 16.5);
          setState(() {});
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<GameStateProvider>();
    final me = state.me;
    final room = state.room;

    if (me == null || room == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final centerLat = room.centerLat != 0.0 ? room.centerLat : me.lat;
    final centerLng = room.centerLng != 0.0 ? room.centerLng : me.lng;
    final centerPos = ll.LatLng(centerLat != 0.0 ? centerLat : 37.7749, centerLng != 0.0 ? centerLng : -122.4194);

    return Scaffold(
      backgroundColor: const Color(0xFF0F141C),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161E2E),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "ITEM & DRINKS SETUP",
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Colors.cyanAccent),
            ),
            Text(
              "${state.pickups.length} placed · Tap map to add",
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
          ],
        ),
        actions: [
          ValueListenableBuilder<MapStyle>(
            valueListenable: MapConfig.activeStyleNotifier,
            builder: (context, style, _) => IconButton(
              icon: Icon(
                MapConfig.styleIcon,
                color: style == MapStyle.satellite ? Colors.greenAccent : Colors.cyanAccent,
              ),
              tooltip: "Switch: ${MapConfig.styleDisplayName}",
              onPressed: () => MapConfig.cycleStyle(),
            ),
          ),
          TextButton.icon(
            icon: const Icon(Icons.check_circle, color: Colors.cyanAccent, size: 20),
            label: const Text("DONE", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Stack(
        children: [
          // 1. Interactive Map
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: centerPos,
              initialZoom: 16.5,
              maxZoom: 21.5,
              minZoom: 3.0,
              onTap: (tapPosition, point) {
                if (_deleteMode) return;
                state.addPickupManual(_selectedType, point.latitude, point.longitude);
              },
            ),
            children: [
              ValueListenableBuilder<MapStyle>(
                valueListenable: MapConfig.activeStyleNotifier,
                builder: (context, style, _) => MapConfig.buildTacticalTileLayer(style),
              ),

              // Safe Zone Boundary Preview
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: centerPos,
                    radius: room.zoneConfig.initialRadiusMeters,
                    useRadiusInMeter: true,
                    color: Colors.cyanAccent.withOpacity(0.08),
                    borderColor: Colors.cyanAccent,
                    borderStrokeWidth: 2.5,
                  ),
                ],
              ),

              // Placed Pickups
              MarkerLayer(
                markers: state.pickups.map((item) {
                  return Marker(
                    point: ll.LatLng(item.lat, item.lng),
                    width: 38,
                    height: 38,
                    child: GestureDetector(
                      onTap: () {
                        state.removePickup(item.id);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text("Removed item!"), duration: Duration(milliseconds: 700)),
                        );
                      },
                      child: _buildPickupMarker(item),
                    ),
                  );
                }).toList(),
              ),

              // Host Position
              MarkerLayer(
                markers: [
                  Marker(
                    point: ll.LatLng(me.lat, me.lng),
                    width: 28,
                    height: 28,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blueAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(Icons.my_location, color: Colors.white, size: 16),
                    ),
                  ),
                ],
              ),
            ],
          ),

          // 2. Quick Actions Top Banner
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E293B).withOpacity(0.95),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      side: const BorderSide(color: Colors.cyanAccent),
                    ),
                    icon: const Icon(Icons.auto_awesome, color: Colors.cyanAccent, size: 16),
                    label: Text(
                      "AUTO-SCALE (${state.lobbyRoster.length} PLAYERS)",
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                    onPressed: () {
                      state.autoAllocateSupplementsBasedOnPlayerCount();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            "Auto-allocated ${state.pickups.length} health supplements scaled to ${state.shadowCount} Shadows and ${state.hunterCount} Hunters!",
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E293B).withOpacity(0.95),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      side: const BorderSide(color: Colors.orangeAccent),
                    ),
                    icon: const Icon(Icons.bolt, color: Colors.orangeAccent, size: 16),
                    label: const Text("+HUNTER", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.orangeAccent)),
                    onPressed: () {
                      state.autoAllocateHunterBoosters();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text("Added Hunter Energy Boosters! Total: ${state.pickups.length}"),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B).withOpacity(0.95),
                    side: const BorderSide(color: Colors.white24),
                  ),
                  icon: const Icon(Icons.delete_sweep, color: Colors.redAccent, size: 20),
                  tooltip: "Clear All Pickups",
                  onPressed: () {
                    state.clearPickups();
                  },
                ),
              ],
            ),
          ),

          // 3. Bottom Tool Selector Palette
          Positioned(
            bottom: 24,
            left: 12,
            right: 12,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF111827).withOpacity(0.95),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "TAP MAP TO PLACE SELECTED ITEM",
                    style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.2),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildToolButton(
                          type: PickupType.healthDrink,
                          label: "Shadow Drink",
                          icon: Icons.local_drink,
                          color: Colors.greenAccent,
                        ),
                        const SizedBox(width: 6),
                        _buildToolButton(
                          type: PickupType.hunterBooster,
                          label: "Hunter Boost",
                          icon: Icons.bolt,
                          color: Colors.orangeAccent,
                        ),
                        const SizedBox(width: 6),
                        _buildToolButton(
                          type: PickupType.extraLife,
                          label: "Extra Life",
                          icon: Icons.favorite,
                          color: Colors.pinkAccent,
                        ),
                        const SizedBox(width: 6),
                        _buildToolButton(
                          type: PickupType.ghostCloak,
                          label: "Ghost (3m)",
                          icon: Icons.blur_on,
                          color: Colors.purpleAccent,
                        ),
                        const SizedBox(width: 6),
                        _buildToolButton(
                          type: PickupType.radarBoost,
                          label: "Radar",
                          icon: Icons.radar,
                          color: Colors.amberAccent,
                        ),
                        const SizedBox(width: 6),
                        _buildToolButton(
                          type: PickupType.flareGun,
                          label: "Flare Gun",
                          icon: Icons.flare,
                          color: Colors.deepOrangeAccent,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 3. Floating Recenter to My Location Button
          Positioned(
            right: 16,
            bottom: 112,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _recenterToCurrentGps(),
                borderRadius: BorderRadius.circular(30),
                child: Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFF161E2E).withOpacity(0.92),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.cyanAccent, width: 1.5),
                    boxShadow: [
                      BoxShadow(color: Colors.cyanAccent.withOpacity(0.35), blurRadius: 10),
                    ],
                  ),
                  child: const Icon(Icons.my_location, color: Colors.cyanAccent, size: 22),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolButton({
    required PickupType type,
    required String label,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = _selectedType == type && !_deleteMode;

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedType = type;
          _deleteMode = false;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.2) : Colors.white.withOpacity(0.04),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? color : Colors.white12,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: isSelected ? color : Colors.white60, size: 24),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? color : Colors.white70,
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPickupMarker(Pickup item) {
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
        icon = Icons.flare;
        color = Colors.deepOrangeAccent;
        break;
    }

    return Container(
      decoration: BoxDecoration(
        color: color.withOpacity(0.25),
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
        boxShadow: [
          BoxShadow(color: color.withOpacity(0.5), blurRadius: 6),
        ],
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }
}
