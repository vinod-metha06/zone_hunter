import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../config/supabase_config.dart';
import '../config/map_config.dart';
import '../models/player.dart';
import '../models/zone_config.dart';
import '../providers/game_state_provider.dart';
import '../services/bluetooth_guardian.dart';
import '../services/game_realtime_service.dart';
import 'waiting_room_screen.dart';

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final _roomIdController = TextEditingController(text: 'ZONE1');
  final _nameController = TextEditingController(text: 'Agent');

  PlayerRole _selectedRole = PlayerRole.hunter;
  bool _isHost = false;
  bool _isLoading = false;
  bool _roomAlreadyHasHost = false;
  bool _checkingRoomHost = false;
  Timer? _roomCheckDebounce;

  @override
  void initState() {
    super.initState();
    _roomIdController.addListener(_onRoomCodeChanged);
    _checkRoomHost(_roomIdController.text);
  }

  @override
  void dispose() {
    _roomCheckDebounce?.cancel();
    _roomIdController.removeListener(_onRoomCodeChanged);
    _roomIdController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _onRoomCodeChanged() {
    _roomCheckDebounce?.cancel();
    _roomCheckDebounce = Timer(const Duration(milliseconds: 450), () {
      _checkRoomHost(_roomIdController.text);
    });
  }

  Future<void> _checkRoomHost(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) {
      if (mounted) {
        setState(() {
          _roomAlreadyHasHost = false;
          _checkingRoomHost = false;
        });
      }
      return;
    }

    if (mounted) setState(() => _checkingRoomHost = true);
    final hasHost = await GameRealtimeService().checkRoomHasHost(code);
    if (!mounted) return;
    setState(() {
      _checkingRoomHost = false;
      _roomAlreadyHasHost = hasHost;
      if (hasHost) {
        _isHost = false;
      }
    });
  }

  // Customizable Host Zone Settings
  double _initialRadius = 500.0;
  int _totalZones = 4;
  int _waitMinutes = 2;
  int _shrinkSeconds = 45;

  // Hunter Options
  int _hunterCount = 1;
  bool _randomizeHunters = false;
  HunterVisibilityMode _hunterVisibility = HunterVisibilityMode.visibleUntilZone;
  bool _isVirtualMode = false;

  String _generateRandomCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random();
    return List.generate(4, (index) => chars[random.nextInt(chars.length)]).join();
  }

  @override
  Widget build(BuildContext context) {
    final cutoffZone = _totalZones > 1 ? _totalZones - 1 : 1;

    return Scaffold(
      backgroundColor: const Color(0xFF0F141C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          "ZONE HUNTER",
          style: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 3,
            color: Colors.cyanAccent,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Subtitle
            const Center(
              child: Text(
                "Play safe...",
                style: TextStyle(color: Colors.white54, fontSize: 13, letterSpacing: 1.5),
              ),
            ),
            const SizedBox(height: 24),

            // Player Info Card
            _buildCard(
              title: "PLAYER PROFILE",
              child: Column(
                children: [
                  TextField(
                    controller: _nameController,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: "Your Nickname",
                      prefixIcon: Icon(Icons.person, color: Colors.cyanAccent),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _roomIdController,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 2),
                          decoration: const InputDecoration(
                            labelText: "Room Code",
                            prefixIcon: Icon(Icons.meeting_room, color: Colors.cyanAccent),
                          ),
                        ),
                      ),
                      if (_isHost) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.refresh, color: Colors.cyanAccent),
                          tooltip: "Generate Random Code",
                          onPressed: () {
                            setState(() {
                              _roomIdController.text = _generateRandomCode();
                            });
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Game Mode Selector (Real-World GPS vs Virtual 3D World)
            _buildCard(
              title: "GAME MODE",
              child: Row(
                children: [
                  Expanded(
                    child: _buildModeCard(
                      isVirtual: false,
                      title: "REAL GPS",
                      subtitle: "Outdoor · BLE 1m",
                      icon: Icons.public,
                      color: Colors.cyanAccent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildModeCard(
                      isVirtual: true,
                      title: "3D VIRTUAL",
                      subtitle: "Play anywhere · 3D",
                      icon: Icons.view_in_ar,
                      color: Colors.purpleAccent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Role Selector
            _buildCard(
              title: "SELECT YOUR ROLE",
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildRoleButton(
                          role: PlayerRole.hunter,
                          title: "TAGGER",
                          subtitle: "Tag & freeze runners",
                          icon: Icons.flash_on,
                          color: Colors.redAccent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildRoleButton(
                          role: PlayerRole.shadow,
                          title: "RUNNER",
                          subtitle: "Evade & unfreeze allies",
                          icon: Icons.directions_run,
                          color: Colors.cyanAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildRoleButton(
                    role: PlayerRole.spectator,
                    title: "OBSERVER (SPECTATOR)",
                    subtitle: "Watch full game from above · Live view of both teams",
                    icon: Icons.remove_red_eye,
                    color: Colors.amberAccent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Host Mode Switch & Settings
            _buildCard(
              title: "HOST CONFIGURATION",
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    title: const Text("I am the Room Host", style: TextStyle(color: Colors.white)),
                    subtitle: _roomAlreadyHasHost
                        ? const Text(
                            "Host already exists for this room — joining as player",
                            style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
                          )
                        : (_checkingRoomHost
                            ? const Text(
                                "Checking room host status...",
                                style: TextStyle(color: Colors.white38, fontSize: 11),
                              )
                            : const Text(
                                "Disabled by default · Enable only to create a new room",
                                style: TextStyle(color: Colors.white38, fontSize: 11),
                              )),
                    value: _roomAlreadyHasHost ? false : _isHost,
                    activeColor: Colors.cyanAccent,
                    onChanged: _roomAlreadyHasHost
                        ? null
                        : (val) {
                            HapticFeedback.selectionClick();
                            setState(() => _isHost = val);
                          },
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: _isHost
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                    const Divider(color: Colors.white24),
                    const Text(
                      "TAGGER SETTINGS",
                      style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 1.2),
                    ),
                    const SizedBox(height: 8),

                    // Hunter Count
                    _buildSlider(
                      title: "Number of Taggers: $_hunterCount",
                      value: _hunterCount.toDouble(),
                      min: 1,
                      max: 4,
                      divisions: 3,
                      onChanged: (val) => setState(() => _hunterCount = val.toInt()),
                    ),

                    // Random Assignment Toggle
                    SwitchListTile(
                      title: const Text("Randomly Assign Roles on Launch", style: TextStyle(color: Colors.white, fontSize: 14)),
                      subtitle: const Text("System secretly picks Taggers from lobby", style: TextStyle(color: Colors.white38, fontSize: 11)),
                      value: _randomizeHunters,
                      activeColor: Colors.redAccent,
                      onChanged: (val) => setState(() => _randomizeHunters = val),
                    ),

                    const SizedBox(height: 10),
                    const Text(
                      "TAGGER VISIBILITY ON RUNNERS' MAP",
                      style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<HunterVisibilityMode>(
                      value: _hunterVisibility,
                      dropdownColor: const Color(0xFF1E293B),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                      items: [
                        DropdownMenuItem(
                          value: HunterVisibilityMode.visibleUntilZone,
                          child: Text("Visible until Zone $cutoffZone (2nd Last Zone)"),
                        ),
                        const DropdownMenuItem(
                          value: HunterVisibilityMode.alwaysVisible,
                          child: Text("Always Visible on GPS Map"),
                        ),
                        const DropdownMenuItem(
                          value: HunterVisibilityMode.alwaysInvisible,
                          child: Text("Completely Invisible (Pure Stealth Radar)"),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _hunterVisibility = val);
                      },
                    ),

                    const SizedBox(height: 16),
                    const Divider(color: Colors.white24),
                    const Text(
                      "ZONE & COLLAPSE SETTINGS",
                      style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 1.2),
                    ),
                    const SizedBox(height: 8),

                    _buildSlider(
                      title: "Initial Radius: ${_initialRadius.toInt()} meters",
                      value: _initialRadius,
                      min: 100,
                      max: 1500,
                      divisions: 14,
                      onChanged: (val) => setState(() => _initialRadius = val),
                    ),
                    _buildSlider(
                      title: "Total Zones: $_totalZones",
                      value: _totalZones.toDouble(),
                      min: 2,
                      max: 6,
                      divisions: 4,
                      onChanged: (val) => setState(() => _totalZones = val.toInt()),
                    ),
                    _buildSlider(
                      title: "Zone Hold Time: $_waitMinutes min",
                      value: _waitMinutes.toDouble(),
                      min: 1,
                      max: 10,
                      divisions: 9,
                      onChanged: (val) => setState(() => _waitMinutes = val.toInt()),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.cyanAccent.withOpacity(0.3)),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.adjust, color: Colors.cyanAccent, size: 16),
                              SizedBox(width: 6),
                              Text("Final Zone: 20m Radius (Sudden Death)", style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                            ],
                          ),
                          SizedBox(height: 4),
                          Text("Storm Damage: Hunter 100s max (1s = -1 HP) · Shadows 200s max (2s = -1 HP)", style: TextStyle(color: Colors.white54, fontSize: 10)),
                        ],
                      ),
                    ),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            // Launch Button
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _selectedRole == PlayerRole.hunter
                    ? Colors.redAccent
                    : (_selectedRole == PlayerRole.spectator ? Colors.amberAccent : Colors.cyanAccent),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _isLoading ? null : _joinLobby,
              child: _isLoading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.black),
                    )
                  : Text(
                      _isHost ? "CREATE & OPEN LOBBY" : "JOIN ROOM",
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 1.5),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeCard({
    required bool isVirtual,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = _isVirtualMode == isVirtual;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _isVirtualMode = isVirtual);
      },
      child: AnimatedScale(
        scale: isSelected ? 1.02 : 0.98,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isSelected ? color.withOpacity(0.18) : Colors.white.withOpacity(0.04),
            border: Border.all(
              color: isSelected ? color : Colors.white24,
              width: isSelected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Icon(icon, color: isSelected ? color : Colors.white54, size: 28),
              const SizedBox(height: 6),
              Text(title, style: TextStyle(color: isSelected ? color : Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 10), textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoleButton({
    required PlayerRole role,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = _selectedRole == role;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _selectedRole = role);
      },
      child: AnimatedScale(
        scale: isSelected ? 1.02 : 0.98,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isSelected ? color.withOpacity(0.18) : Colors.white.withOpacity(0.04),
            border: Border.all(
              color: isSelected ? color : Colors.white24,
              width: isSelected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(12),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: color.withOpacity(0.28),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Column(
            children: [
              Icon(icon, color: isSelected ? color : Colors.white54, size: 32),
              const SizedBox(height: 8),
              Text(title, style: TextStyle(color: isSelected ? color : Colors.white, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 11), textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlider({
    required String title,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          activeColor: Colors.cyanAccent,
          inactiveColor: Colors.white12,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF161E2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1.2)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  void _joinLobby() async {
    setState(() => _isLoading = true);

    // 1. Enforce Bluetooth Enabled Check Before Entering Lobby (Real-World GPS Mode only)
    if (!_isVirtualMode) {
      final isBtOn = await BluetoothGuardian().isBluetoothEnabled();
      if (!isBtOn) {
        setState(() => _isLoading = false);
        if (!mounted) return;
        _showBluetoothRequiredDialog();
        return;
      }
    }

    final provider = context.read<GameStateProvider>();
    final zoneConfig = ZoneConfig(
      initialRadiusMeters: _initialRadius,
      finalRadiusMeters: 20.0,
      totalZones: _totalZones,
      waitDuration: Duration(minutes: _waitMinutes),
      shrinkDuration: Duration(seconds: _shrinkSeconds),
      hunterCount: _hunterCount,
      randomizeHunters: _randomizeHunters,
      hunterVisibility: _hunterVisibility,
      isVirtualMode: _isVirtualMode,
    );

    try {
      await provider.initRoom(
        roomId: _roomIdController.text.trim().toUpperCase(),
        nickname: _nameController.text.trim(),
        role: _selectedRole,
        isHost: _isHost,
        customZoneConfig: zoneConfig,
      );

      setState(() => _isLoading = false);

      if (mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const WaitingRoomScreen()),
        );
      }
    } catch (e) {
      final errText = e.toString();
      setState(() {
        _isLoading = false;
        if (errText.contains("already has a Host")) {
          _roomAlreadyHasHost = true;
          _isHost = false;
        }
      });
      if (!mounted) return;
      if (errText.contains("Room is full")) {
        _showRoomFullDialog();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error joining room: $e"), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  void _showRoomFullDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E2430),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Colors.redAccent, width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.group_off, color: Colors.redAccent, size: 28),
            SizedBox(width: 10),
            Text(
              "LOBBY FULL (40/40)",
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 16,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        content: const Text(
          "This game room has reached the maximum limit of 40 players.\n\nPlease join another room code or create a new lobby.",
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyanAccent,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text("OK", style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  void _showBluetoothRequiredDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E2430),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Colors.redAccent, width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.bluetooth_disabled, color: Colors.redAccent, size: 28),
            SizedBox(width: 10),
            Text(
              "BLUETOOTH REQUIRED",
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 16,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "ZoneHunter requires Bluetooth to be ENABLED to enter the lobby and play.",
              style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.redAccent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.redAccent.withOpacity(0.3)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield, color: Colors.redAccent, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Anti-Cheat Notice: Physical 1-meter tagging and revive detection rely on BLE proximity. Turning off Bluetooth during a match results in immediate elimination!",
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              "Please turn on Bluetooth in your device settings to continue.",
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text("CANCEL", style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyanAccent,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.bluetooth, size: 18),
            label: const Text("ENABLE & RETRY", style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
              Navigator.of(ctx).pop();
              // Attempt to turn on Bluetooth (Android) or re-check
              await BluetoothGuardian().requestEnable();
              _joinLobby();
            },
          ),
        ],
      ),
    );
  }

  void _showSupabaseConfigDialog({bool mustConfigureToPlay = false}) {
    final urlController = TextEditingController(
      text: SupabaseConfig.isConfigured ? SupabaseConfig.url : '',
    );
    final keyController = TextEditingController(
      text: SupabaseConfig.isConfigured ? SupabaseConfig.anonKey : '',
    );
    final cartoController = TextEditingController(
      text: MapConfig.cartoApiKey,
    );
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E2430),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: SupabaseConfig.isConfigured ? Colors.cyanAccent : Colors.orangeAccent,
              width: 1.5,
            ),
          ),
          title: Row(
            children: [
              Icon(
                SupabaseConfig.isConfigured ? Icons.cloud_done : Icons.cloud_sync,
                color: SupabaseConfig.isConfigured ? Colors.cyanAccent : Colors.orangeAccent,
                size: 26,
              ),
              const SizedBox(width: 10),
              const Text(
                "SUPABASE SETUP",
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (mustConfigureToPlay) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.orangeAccent.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orangeAccent.withOpacity(0.4)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.orangeAccent, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Supabase is required for real-time player GPS syncing & tag detection.",
                            style: TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Text(
                  "Enter your project credentials from supabase.com:",
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: urlController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: "Project URL",
                    hintText: "https://xyzcompany.supabase.co",
                    prefixIcon: Icon(Icons.link, color: Colors.cyanAccent, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: keyController,
                  obscureText: true,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: "Anon Public API Key",
                    hintText: "eyJhbGciOi...",
                    prefixIcon: Icon(Icons.key, color: Colors.cyanAccent, size: 20),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: cartoController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: "CARTO Basemap API Key (Optional)",
                    hintText: "Leave blank for free Satellite & Dark map",
                    prefixIcon: Icon(Icons.map, color: Colors.cyanAccent, size: 20),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "📌 Quick Setup Steps:",
                        style: TextStyle(color: Colors.cyanAccent, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(height: 4),
                      Text(
                        "1. Go to supabase.com (free) -> New Project\n2. Open Project Settings -> API\n3. Copy Project URL and anon public key\n4. Paste above or edit lib/config/supabase_config.dart",
                        style: TextStyle(color: Colors.white54, fontSize: 10, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text("CANCEL", style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.cyanAccent,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: isSaving
                  ? null
                  : () async {
                      final url = urlController.text.trim();
                      final key = keyController.text.trim();
                      if (url.isEmpty || key.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text("Please fill in both URL and Anon Key")),
                        );
                        return;
                      }

                      setDialogState(() => isSaving = true);
                      MapConfig.setCartoApiKey(cartoController.text);
                      final success = await SupabaseConfig.updateCredentials(
                        newUrl: url,
                        newAnonKey: key,
                      );
                      setDialogState(() => isSaving = false);

                      if (mounted) {
                        Navigator.of(ctx).pop();
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              success
                                  ? "Supabase connected successfully!"
                                  : "Initialized with new credentials",
                            ),
                            backgroundColor: Colors.cyanAccent,
                          ),
                        );
                      }
                    },
              child: isSaving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text("SAVE & CONNECT", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}
