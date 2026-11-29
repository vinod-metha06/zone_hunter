import 'package:flutter/material.dart';
import '../../providers/game_state_provider.dart';

/// Animated Backup Inventory button & expandable drawer for Shadows (Runners).
///
/// Displays stored Health Supplements and Flare Guns, animates when new items
/// are stored or used, and lets the player consume Health Supplements on demand.
class BackupPackWidget extends StatefulWidget {
  final GameStateProvider state;

  const BackupPackWidget({super.key, required this.state});

  @override
  State<BackupPackWidget> createState() => _BackupPackWidgetState();
}

class _BackupPackWidgetState extends State<BackupPackWidget>
    with TickerProviderStateMixin {
  bool _isExpanded = false;
  int _lastItemCount = 0;
  bool _showHealBurst = false;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseScale;

  late final AnimationController _healController;
  late final Animation<double> _healScale;
  late final Animation<double> _healOpacity;

  @override
  void initState() {
    super.initState();
    _lastItemCount = widget.state.totalBackupItemsCount;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _pulseScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.22), weight: 50),
      TweenSequenceItem(tween: Tween(begin: 1.22, end: 1.0), weight: 50),
    ]).animate(CurvedAnimation(parent: _pulseController, curve: Curves.easeOut));

    _healController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _healScale = Tween<double>(begin: 0.7, end: 1.35).animate(
      CurvedAnimation(parent: _healController, curve: Curves.easeOutBack),
    );
    _healOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _healController,
        curve: const Interval(0.45, 1.0, curve: Curves.easeOut),
      ),
    );
    _healController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _showHealBurst = false);
      }
    });
  }

  @override
  void didUpdateWidget(covariant BackupPackWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currentCount = widget.state.totalBackupItemsCount;
    if (currentCount > _lastItemCount) {
      _pulseController.forward(from: 0.0);
    }
    _lastItemCount = currentCount;
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _healController.dispose();
    super.dispose();
  }

  void _handleUseSupplement() {
    final used = widget.state.useHealthSupplement();
    if (used) {
      setState(() => _showHealBurst = true);
      _healController.forward(from: 0.0);
    } else if ((widget.state.me?.hp ?? 0) >= 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("HP is already full! Save it for when you need it."),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final me = state.me;
    if (me == null || !me.isShadow || !me.isAlive) {
      return const SizedBox.shrink();
    }

    final totalItems = state.totalBackupItemsCount;
    final hasSupplements = state.myHealthSupplementsCount > 0;
    final hasFlare = state.myFlareGunCount > 0;
    final hasHunterGun = state.hasHunterGun;
    final hunterInRange =
        state.nearestHunterDistance != null && state.nearestHunterDistance! <= 25.0;
    final canHeal = me.hp < 100;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Healing burst animation overlay when supplement is consumed
        if (_showHealBurst)
          AnimatedBuilder(
            animation: _healController,
            builder: (context, child) {
              return Opacity(
                opacity: _healOpacity.value,
                child: Transform.scale(
                  scale: _healScale.value,
                  child: child,
                ),
              );
            },
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.greenAccent.withOpacity(0.9),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.greenAccent.withOpacity(0.6),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.favorite, color: Colors.black, size: 16),
                  SizedBox(width: 4),
                  Text(
                    "+50 HP RESTORED!",
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),

        // Animated Expandable Backup Drawer
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomLeft,
          child: _isExpanded
              ? Container(
                  width: 245,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111827).withOpacity(0.95),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.greenAccent.withOpacity(0.6),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.55),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.backpack, color: Colors.greenAccent, size: 16),
                              SizedBox(width: 6),
                              Text(
                                "BACKUP PACK",
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ],
                          ),
                          GestureDetector(
                            onTap: () => setState(() => _isExpanded = false),
                            child: const Icon(Icons.close, color: Colors.white54, size: 16),
                          ),
                        ],
                      ),
                      const Divider(color: Colors.white12, height: 14),

                      // 1. Health Supplements Row
                      _buildBackupItemRow(
                        icon: Icons.local_drink,
                        color: Colors.greenAccent,
                        title: "Health Supplement",
                        subtitle: "+50 HP",
                        count: state.myHealthSupplementsCount,
                        actionLabel: canHeal ? "USE" : "FULL",
                        actionEnabled: hasSupplements && canHeal,
                        onTap: hasSupplements ? _handleUseSupplement : null,
                      ),

                      // 2. Flare Gun Row (if carried)
                      if (hasFlare) ...[
                        const SizedBox(height: 8),
                        _buildBackupItemRow(
                          icon: Icons.fireplace,
                          color: Colors.deepOrangeAccent,
                          title: "Signal Beacon",
                          subtitle: "Calls Airdrop",
                          count: state.myFlareGunCount,
                          actionLabel: "FIRE",
                          actionEnabled: true,
                          onTap: () {
                            state.fireFlareGun();
                            setState(() => _isExpanded = false);
                          },
                        ),
                      ],

                      // 3. Hunter Killing Gun Row (if looted from Airdrop)
                      if (hasHunterGun) ...[
                        const SizedBox(height: 8),
                        _buildBackupItemRow(
                          icon: Icons.gps_fixed,
                          color: Colors.redAccent,
                          title: "Hunter Gun",
                          subtitle: hunterInRange
                              ? "-50 HP · ${state.hunterGunTimeFormatted}"
                              : "Need Hunter <25m (${state.hunterGunTimeFormatted})",
                          count: state.myHunterGunCount,
                          actionLabel: hunterInRange ? "FIRE" : "WAIT",
                          actionEnabled: hunterInRange,
                          onTap: hunterInRange
                              ? () {
                                  state.fireHunterGun();
                                  setState(() => _isExpanded = false);
                                }
                              : null,
                        ),
                      ],
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),

        // Floating Backup Trigger Button with Pulse Animation & Count Badge
        ScaleTransition(
          scale: _pulseScale,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF111827).withOpacity(0.92),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: totalItems > 0 ? Colors.greenAccent : Colors.white24,
                    width: 1.6,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (totalItems > 0 ? Colors.greenAccent : Colors.black)
                          .withOpacity(0.35),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.backpack,
                      color: totalItems > 0 ? Colors.greenAccent : Colors.white54,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      "BACKUP",
                      style: TextStyle(
                        color: totalItems > 0 ? Colors.white : Colors.white60,
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                        letterSpacing: 0.8,
                      ),
                    ),
                    if (totalItems > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.greenAccent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          "$totalItems",
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w900,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBackupItemRow({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required int count,
    required String actionLabel,
    required bool actionEnabled,
    required VoidCallback? onTap,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: count > 0 ? color.withOpacity(0.35) : Colors.white10,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: count > 0 ? color : Colors.white30, size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "$title (x$count)",
                  style: TextStyle(
                    color: count > 0 ? Colors.white : Colors.white38,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: count > 0 ? color : Colors.white24,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: onTap,
            style: ElevatedButton.styleFrom(
              backgroundColor: actionEnabled ? color : Colors.white12,
              foregroundColor: actionEnabled ? Colors.black : Colors.white38,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(
              actionLabel,
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}
