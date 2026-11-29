import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/player.dart';
import '../providers/game_state_provider.dart';
import 'game_screen.dart';
import 'item_placement_screen.dart';

class WaitingRoomScreen extends StatefulWidget {
  const WaitingRoomScreen({super.key});

  @override
  State<WaitingRoomScreen> createState() => _WaitingRoomScreenState();
}

class _WaitingRoomScreenState extends State<WaitingRoomScreen> {
  bool _navigated = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<GameStateProvider>();
    final room = state.room;
    final me = state.me;

    // Auto-transition to GameScreen when match starts
    if (state.hasMatchStarted && !_navigated) {
      _navigated = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const GameScreen()),
        );
      });
    }

    if (room == null || me == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F141C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          "ZONE LOBBY",
          style: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 2.5,
            color: Colors.cyanAccent,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.exit_to_app, color: Colors.white54),
            tooltip: "Leave Lobby",
            onPressed: () {
              state.leaveRoom();
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Room Code Banner
              _buildRoomCodeCard(context, room.id),
              const SizedBox(height: 16),

              // 2. Zone Settings Brief
              _buildZoneSummary(room),
              const SizedBox(height: 12),

              // 2.5 Bluetooth Anti-Cheat Sentinel Active & Game Rules Pill
              _buildBluetoothStatusBanner(),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.cyanAccent.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.cyanAccent.withOpacity(0.2)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.info_outline, color: Colors.cyanAccent, size: 14),
                    SizedBox(width: 6),
                    Text(
                      "Max 40 Players · Min 2 to Start (1 Tagger & 1 Runner)",
                      style: TextStyle(color: Colors.cyanAccent, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 3. Player Count & Roles Counter
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "PLAYERS JOINED (${state.lobbyRoster.length}/40)",
                    style: TextStyle(
                      color: state.isLobbyFull ? Colors.redAccent : Colors.white70,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      fontSize: 13,
                    ),
                  ),
                  Row(
                    children: [
                      _buildMiniBadge("${state.hunterCount} Taggers", Colors.redAccent),
                      const SizedBox(width: 6),
                      _buildMiniBadge("${state.shadowCount} Runners", Colors.cyanAccent),
                      if (state.spectatorCount > 0) ...[
                        const SizedBox(width: 6),
                        _buildMiniBadge("${state.spectatorCount} Observers", Colors.amberAccent),
                      ],
                      if (state.isLobbyFull) ...[
                        const SizedBox(width: 6),
                        _buildMiniBadge("FULL", Colors.redAccent),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // 4. Live Roster List
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF161E2E),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: state.lobbyRoster.isEmpty
                      ? const Center(
                          child: Text("Waiting for players...", style: TextStyle(color: Colors.white38)),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: state.lobbyRoster.length,
                          separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                          itemBuilder: (context, index) {
                            final player = state.lobbyRoster[index];
                            final isMe = player.id == me.id;
                            return _buildPlayerTile(player, isMe);
                          },
                        ),
                ),
              ),
              const SizedBox(height: 16),

              // 5. Host Action vs Joiner Waiting Status
              if (state.isHost) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.cyanAccent,
                    side: const BorderSide(color: Colors.cyanAccent),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.pin_drop, size: 20),
                  label: Text(
                    state.pickups.isEmpty
                        ? "SETUP MAP (Auto-Scale to ${state.lobbyRoster.length} Players or Manual)"
                        : "MAP ITEMS (${state.pickups.length} Supplements Placed) · EDIT",
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 1.1),
                  ),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ItemPlacementScreen()),
                    );
                  },
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: state.canStartMatch ? Colors.cyanAccent : const Color(0xFF263238),
                    foregroundColor: state.canStartMatch ? Colors.black : Colors.white38,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: state.canStartMatch ? 8 : 0,
                  ),
                  icon: Icon(
                    state.canStartMatch ? Icons.play_arrow_rounded : Icons.lock_outline,
                    size: 26,
                    color: state.canStartMatch ? Colors.black : Colors.white38,
                  ),
                  label: Text(
                    state.canStartMatch
                        ? "LAUNCH FREEZE TAG"
                        : "WAITING FOR PLAYERS (MIN 2)",
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: state.canStartMatch ? 16 : 13,
                      letterSpacing: 1.2,
                    ),
                  ),
                  onPressed: () {
                    if (!state.canStartMatch) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: Colors.red.shade900,
                          content: Text(
                            "Cannot start match: ${state.cannotStartReason ?? 'Need at least 1 Tagger and 1 Runner!'}",
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          duration: const Duration(seconds: 3),
                        ),
                      );
                      return;
                    }
                    state.startMatch();
                  },
                ),
                if (!state.canStartMatch && state.cannotStartReason != null) ...[
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      "⚠️ ${state.cannotStartReason}",
                      style: const TextStyle(
                        color: Colors.amberAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ] else
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.cyanAccent),
                      ),
                      SizedBox(width: 12),
                      Text(
                        "Waiting for host to launch...",
                        style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoomCodeCard(BuildContext context, String roomId) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF161E2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.cyanAccent.withOpacity(0.4)),
        boxShadow: [
          BoxShadow(
            color: Colors.cyanAccent.withOpacity(0.08),
            blurRadius: 16,
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "ROOM CODE",
                style: TextStyle(color: Colors.white38, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.5),
              ),
              const SizedBox(height: 4),
              Text(
                roomId,
                style: const TextStyle(
                  color: Colors.cyanAccent,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                ),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.copy_rounded, color: Colors.cyanAccent),
            tooltip: "Copy Room Code",
            onPressed: () {
              Clipboard.setData(ClipboardData(text: roomId));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text("Room code '$roomId' copied to clipboard!"),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildZoneSummary(dynamic room) {
    final cfg = room.zoneConfig;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildParamIcon(Icons.radar, "${cfg.initialRadiusMeters.toInt()}m Init"),
          _buildParamIcon(Icons.adjust, "Final: 20m"),
          _buildParamIcon(Icons.layers, "${cfg.totalZones} Zones"),
          _buildParamIcon(Icons.timer, "${cfg.waitDuration.inMinutes}m"),
        ],
      ),
    );
  }

  Widget _buildParamIcon(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, color: Colors.white54, size: 16),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _buildMiniBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildPlayerTile(Player player, bool isMe) {
    Color color;
    IconData icon;
    if (player.isHunter) {
      color = Colors.redAccent;
      icon = Icons.flash_on;
    } else if (player.isSpectator) {
      color = Colors.amberAccent;
      icon = Icons.remove_red_eye;
    } else {
      color = Colors.cyanAccent;
      icon = Icons.directions_run;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          // Avatar
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withOpacity(0.18),
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 2),
            ),
            child: Icon(
              icon,
              color: color,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),

          // Name & You
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    player.nickname,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text("YOU", style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w900)),
                  ),
                ],
              ],
            ),
          ),

          // Host Badge
          if (player.isHost) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: Colors.amber.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.amberAccent),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.star, color: Colors.amberAccent, size: 12),
                  SizedBox(width: 4),
                  Text("HOST", style: TextStyle(color: Colors.amberAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ],

          // Role Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withOpacity(0.5)),
            ),
            child: Text(
              player.roleDisplayName,
              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBluetoothStatusBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.greenAccent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.greenAccent.withOpacity(0.3)),
      ),
      child: const Row(
        children: [
          Icon(Icons.bluetooth_connected, color: Colors.greenAccent, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              "Bluetooth Anti-Cheat Active: Must stay ON during the match",
              style: TextStyle(
                color: Colors.greenAccent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
